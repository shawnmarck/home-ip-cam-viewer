# home-ip-cam-viewer

Omarchy bar widget for [Frigate](https://frigate.video/) cameras — inspired by
[omarchy-unifi-protect](https://github.com/jankeesvw/omarchy-unifi-protect).

![Panel preview](preview.jpg)

One quiet camera icon in the bar. Click for an Omarchy-styled panel (large live
view + thumbnails + recent alert stills). Idle stays cheap (event poll only).
Live decode runs only while the panel is open, or while a **pinned** float is up.

**Plugin id:** `shawnmarck.frigate-cameras`

## Install

```bash
omarchy plugin add https://github.com/shawnmarck/home-ip-cam-viewer.git --enable
omarchy restart shell
```

Or from a local checkout:

```bash
./install.sh
omarchy plugin enable shawnmarck.frigate-cameras
omarchy restart shell
```

Then set your Frigate host in the bar settings panel (or `~/.config/omarchy/shell.json`):

```json
{ "id": "shawnmarck.frigate-cameras", "host": "192.168.1.1", "port": 8971, "scheme": "http" }
```

Defaults assume Frigate on port **8971** (`scheme` `http` or `https`) and go2rtc RTSP on **8554**.

### Auth

Frigate's `:8971` UI often uses a **session JWT**, not a long-lived API key. If you put a browser token in `~/.config/frigate-cam/token`, it will expire (often ~24h) and is **not** auto-refreshed. Prefer an unauthenticated LAN API if your NVR allows it. Token files must be mode `600`; the helper refuses group/world-readable tokens. The token is never passed on a process command line.

```bash
mkdir -p ~/.config/frigate-cam
(umask 077; printf '%s\n' "YOUR_TOKEN" > ~/.config/frigate-cam/token)
chmod 600 ~/.config/frigate-cam/token
```

Pinned float Hyprland rules: see [`hyprland-pin.rules.md`](hyprland-pin.rules.md).

## Usage

| Action | Result |
|--------|--------|
| Click bar icon | Toggle panel |
| Middle-click icon | Open camera in Frigate (browser) |
| Click large view | Open that camera in Frigate |
| Right-click large view / **Pin** chip | Floating muted live window (`mpv`) |
| **Unpin** | Close the float |
| Alert | Icon lights + camera name; optional notify + archive still |

Test the icon without waiting for a detection:

```bash
omarchy-shell shawnmarck.frigate-cameras.test motion front_door
omarchy-shell shawnmarck.frigate-cameras.test clear
```

## CLI

```bash
./bin/frigate-cam --host 192.168.1.1 list
./bin/frigate-cam --host 192.168.1.1 snapshot front_door
./bin/frigate-cam --host 192.168.1.1 stream front_door
./bin/frigate-cam --host 192.168.1.1 pin front_door
./bin/frigate-cam pin-status
./bin/frigate-cam unpin
./bin/frigate-cam --host 192.168.1.1 watch
```

## Requirements

- Omarchy with `omarchy-shell` (Quickshell)
- `python3`, `mpv`
- Optional: ImageMagick (`magick` or `convert`), `libnotify`

## Notes

- Live view prefers go2rtc **sub** streams (`<camera>_sub`) and falls back to the main name (~5 fps on a typical Frigate detect/sub restream). While the panel is open, thumbnails use the same substreams (JPEG stills only until each stream connects). Closing the panel stops every decoder.
- Bar icon: white while Frigate answers a 5-minute `/api/version` ping; grey if not. Alerts still highlight the icon.
- MQTT is not required — `watch` polls Frigate `/api/events` (no event thumbnails) and reconnects on failure.
- Snapshot stills use unique files so the panel can refresh without Qt cache freeze.
- Do not commit Frigate tokens or LAN credentials; keep them in `~/.config/frigate-cam/`.

## License

MIT
