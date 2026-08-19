#!/usr/bin/env python3
"""HTTP helper for frigate-cam. Token is read from a file, never argv/cmdline."""
from __future__ import annotations

import json
import os
import re
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

CAM_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$")


def fail(msg: str, code: int = 1) -> None:
    json.dump({"ok": False, "error": msg}, sys.stdout)
    sys.stdout.write("\n")
    sys.exit(code)


def env(name: str, default: str = "") -> str:
    return os.environ.get(name, default)


def token() -> str:
    t = env("FRIGATE_TOKEN")
    if t:
        return t.strip()
    path = env("FRIGATE_TOKEN_FILE")
    if not path:
        return ""
    p = Path(path)
    if not p.is_file():
        return ""
    try:
        mode = p.stat().st_mode & 0o777
        if mode & 0o077:
            sys.stderr.write(f"frigate-cam: refusing world/group-readable token file {p}\n")
            return ""
    except OSError:
        return ""
    for line in p.read_text(encoding="utf-8", errors="replace").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            return line
    return ""


def opener(insecure: bool) -> urllib.request.OpenerDirector:
    if insecure:
        ctx = ssl._create_unverified_context()
        return urllib.request.build_opener(urllib.request.HTTPSHandler(context=ctx))
    return urllib.request.build_opener()


def request(url: str, timeout: float, dest: Path | None = None) -> tuple[int, bytes]:
    headers = {"Accept": "application/json, image/jpeg, */*"}
    tok = token()
    if tok:
        headers["Authorization"] = "Bearer " + tok
    req = urllib.request.Request(url, headers=headers, method="GET")
    op = opener(env("FRIGATE_TLS_INSECURE", "0") in ("1", "true", "yes"))
    try:
        with op.open(req, timeout=timeout) as resp:
            data = resp.read()
            code = getattr(resp, "status", 200) or 200
            if dest is not None:
                tmp = dest.with_suffix(dest.suffix + f".tmp.{os.getpid()}")
                tmp.write_bytes(data)
                tmp.replace(dest)
            return int(code), data
    except urllib.error.HTTPError as e:
        body = e.read() if e.fp else b""
        return int(e.code), body
    except Exception:
        return 0, b""


def base() -> str:
    scheme = env("FRIGATE_SCHEME", "http").rstrip(":/")
    host = env("FRIGATE_HOST", "192.168.1.1")
    port = env("FRIGATE_PORT", "8971")
    return f"{scheme}://{host}:{port}"


def go2rtc_base() -> str:
    scheme = "http"
    host = env("FRIGATE_HOST", "192.168.1.1")
    port = env("FRIGATE_GO2RTC_PORT", "1984")
    return f"{scheme}://{host}:{port}"


def check_cam(cam: str) -> str:
    if not CAM_RE.match(cam or ""):
        fail("invalid camera id")
    return cam


def cmd_ping() -> None:
    code, body = request(base() + "/api/version", timeout=5)
    if code != 200:
        fail(f"unreachable ({code})")
    text = body.decode("utf-8", errors="replace").strip()
    json.dump({"ok": True, "version": text[:80]}, sys.stdout)
    sys.stdout.write("\n")


def cmd_list() -> None:
    pref = env("FRIGATE_DEFAULT_CAMERA", "front_door")
    code, body = request(base() + "/api/stats", timeout=15)
    if code != 200:
        fail(f"unreachable ({code})")
    try:
        stats = json.loads(body.decode("utf-8"))
    except Exception:
        fail("bad stats json")
    cams = stats.get("cameras") or {}
    out = []
    for name in cams:
        if not CAM_RE.match(str(name)):
            continue
        out.append({
            "id": name,
            "name": str(name).replace("_", " ").title(),
            "connected": True,
        })
    out.sort(key=lambda c: (0 if c["id"] == pref else 1, c["name"].lower()))
    json.dump({"ok": True, "cameras": out}, sys.stdout)
    sys.stdout.write("\n")


def cmd_snapshot() -> None:
    cam = check_cam(sys.argv[2] if len(sys.argv) > 2 else "")
    cache = Path(env("FRIGATE_CACHE_DIR", "/tmp/frigate-cam"))
    cache.mkdir(mode=0o700, parents=True, exist_ok=True)
    dest = cache / f"{cam}-{time.time_ns()}.jpg"
    code, _ = request(f"{base()}/api/{urllib.parse.quote(cam)}/latest.jpg", timeout=20, dest=dest)
    if code != 200 or not dest.is_file() or dest.stat().st_size == 0:
        dest.unlink(missing_ok=True)
        fail(f"snapshot failed ({code})")
    # prune old stills for this camera (keep last 8)
    old = sorted(cache.glob(f"{cam}-*.jpg"), key=lambda p: p.stat().st_mtime, reverse=True)
    for p in old[8:]:
        p.unlink(missing_ok=True)
    sys.stdout.write(str(dest) + "\n")


def cmd_stream() -> None:
    cam = check_cam(sys.argv[2] if len(sys.argv) > 2 else "")
    host = env("FRIGATE_HOST", "192.168.1.1")
    rtsp = env("FRIGATE_RTSP_PORT", "8554")
    sub = f"{cam}_sub"
    chosen = sub
    code, body = request(go2rtc_base() + "/api/streams", timeout=8)
    if code == 200:
        try:
            data = json.loads(body.decode("utf-8"))
            names = set(data.keys()) if isinstance(data, dict) else set()
            if sub in names:
                chosen = sub
            elif cam in names:
                chosen = cam
        except Exception:
            pass
    sys.stdout.write(f"rtsp://{host}:{rtsp}/{chosen}\n")


def cmd_watch_poll() -> None:
    labels = {x.strip().lower() for x in env("FRIGATE_ALERT_LABELS", "").split(",") if x.strip()}
    seen_path = Path(env("FRIGATE_SEEN_FILE", "/tmp/frigate-cam/watch-seen"))
    try:
        after = int(float(env("FRIGATE_AFTER", "0")))
    except ValueError:
        after = 0
    try:
        seen = {x.strip() for x in seen_path.read_text(encoding="utf-8").splitlines() if x.strip()}
    except FileNotFoundError:
        seen = set()
    q = urllib.parse.urlencode({
        "limit": "50",
        "after": str(after),
        "include_thumbnails": "0",
    })
    code, body = request(f"{base()}/api/events?{q}", timeout=10)
    if code == 401 or code == 403:
        fail(f"unauthorized ({code})", 2)
    if code != 200:
        fail(f"events failed ({code})", 3)
    try:
        events = json.loads(body.decode("utf-8"))
    except Exception:
        fail("bad events json", 3)
    if not isinstance(events, list):
        fail("events not a list", 3)
    new_seen = list(seen)
    for ev in sorted(events, key=lambda e: e.get("start_time") or 0):
        eid = ev.get("id") or ""
        if not eid or eid in seen:
            continue
        label = (ev.get("label") or "").lower()
        cam = ev.get("camera") or ""
        seen.add(eid)
        new_seen.append(eid)
        if labels and label not in labels:
            continue
        if not cam or not CAM_RE.match(cam):
            continue
        json.dump({
            "type": "motion",
            "camera": cam,
            "label": label,
            "ended": False,
            "id": eid,
            "ts": ev.get("start_time") or time.time(),
        }, sys.stdout)
        sys.stdout.write("\n")
        sys.stdout.flush()
    new_seen = new_seen[-500:]
    seen_path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    seen_path.write_text("\n".join(new_seen) + ("\n" if new_seen else ""), encoding="utf-8")


def main() -> None:
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "ping":
        cmd_ping()
    elif cmd == "list":
        cmd_list()
    elif cmd == "snapshot":
        cmd_snapshot()
    elif cmd == "stream":
        cmd_stream()
    elif cmd == "watch-poll":
        cmd_watch_poll()
    else:
        fail("unknown http command")


if __name__ == "__main__":
    main()
