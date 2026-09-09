# omarchy-frigate

Omarchy bar widget for [Frigate](https://frigate.video/) cameras — inspired by
[omarchy-unifi-protect](https://github.com/jankeesvw/omarchy-unifi-protect).

![Panel preview](preview.jpg)

One quiet camera icon in the bar. Click for an Omarchy-styled panel (large live
view + thumbnails + recent alert stills). Idle stays cheap (event poll only).
Live decode runs only while the panel is open, a **popout** float is up, or
the **dock** notch is hanging from the bar.
**Pin** keeps the dropdown itself open until you unpin it.
Opening **Dock** or **Popout** closes the panel so you can keep working.

**Plugin id:** `shawnmarck.frigate-cameras`

## Install

```bash
omarchy plugin add https://github.com/shawnmarck/omarchy-frigate.git --enable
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

### Keybind

Add to `~/.config/hypr/bindings.lua` (same family as Audio / Bluetooth / Network):

```lua
o.bind("SUPER + CTRL + M", "Cameras", "omarchy-shell shell toggle shawnmarck.frigate-cameras")
```

Then `hyprctl reload`.

## Usage

| Action | Result |
|--------|--------|
| Click bar icon | Toggle panel (also clears Pin) |
| **SUPER + CTRL + M** | Toggle panel (global). If pinned, brings keys back to it. |
| **← / →** (or h l / j k) | Switch selected camera |
| **1–9** | Jump to camera |
| **p** | Pin / unpin |
| **o** | Popout / close popout |
| **d** | Dock / close dock |
| **Enter** | Open that camera in Frigate |
| **Esc** | Close (or back from review / hide keys) |
| **?** | Show keybinds |
| **Pin** (header) | Keep the overlay from dismissing on outside click |
| **Unpin** (header) | Allow outside-click to close the dropdown again |
| **Dock** | Hang a mini live view from the bar (Apple-notch style). Closes the panel. |
| **Close dock** | Dismiss the notch (hover ×, or Esc) |
| **Popout** | Detach this camera to a floating muted mpv window. Closes the panel. |
| **Close popout** | Kill that float (also resets if you close mpv yourself) |
| Right-click large view | Popout |
| Drag dock | Slide it along the bar (spot is remembered) |
| Right-drag dock | Resize (or pull the far-edge grip). `+` / `-` also, `0` resets. |
| Scroll on dock | Slide it. Ctrl+scroll resizes. |
| ← / → (after docking) | Slide it. Click the dock to take keys back from another app. Home centers, Esc closes, Enter opens panel. |
| **[** / **]** | Slide dock from the camera panel |
| Double-click dock / **Open** | Reopen the full panel (dock stays) |
| Hover dock | Cycle cameras (‹ ›) or close (×) |
| Middle-click icon | Open camera in Frigate (browser) |
| Click large view | Open that camera in Frigate |
| Alert | Icon lights + camera name; optional notify + archive still |

Test the icon without waiting for a detection (off by default; set `"testIpc": true`
in the widget settings first):

```bash
omarchy-shell shawnmarck.frigate-cameras.test motion front_door
omarchy-shell shawnmarck.frigate-cameras.test clear
```

## CLI

```bash
./bin/frigate-cam --host 192.168.1.1 list
./bin/frigate-cam --host 192.168.1.1 snapshot front_door
./bin/frigate-cam --host 192.168.1.1 snapshots front_door driveway hvac
./bin/frigate-cam --host 192.168.1.1 stream front_door
./bin/frigate-cam --host 192.168.1.1 popout front_door
./bin/frigate-cam popout-status
./bin/frigate-cam popout-close
./bin/frigate-cam --host 192.168.1.1 watch
```

## Requirements

- Omarchy with `omarchy-shell` (Quickshell)
- `python3`, `mpv`
- Optional: ImageMagick (`magick`), `libnotify`

## Notes

- Live view uses go2rtc **sub** streams (`rtsp://host:8554/<camera>_sub`) with no probe on open. Stills are warmed in the background so the panel can paint immediately; the large view starts live first, then the other thumbnails after a short delay. Closing the panel stops panel decoders; a dock or popout keeps its own stream. Set `"liveThumbs": false` to keep thumbnails as stills.
- **Dock** is a layer-shell overlay on the bar (hangs below a top bar, up from a bottom bar). Left-drag slides it; right-drag (or the far-edge grip) resizes, keeping aspect. `+` / `-` resize, `0` resets size, Home centers. Ctrl+scroll also resizes. After you dock, arrows should work immediately; click another app to type normally, click the dock to take keys back. Size and position are saved in `~/.local/state/omarchy/frigate-cam-dock.json`. Double-click or hover **Open** to reopen the panel; × or Esc dismisses.
- **Portrait cameras** (Frigate detect height > width, e.g. driveway/hvac at 720x1280) are letterboxed instead of 16:9-cropped, so they do not look zoomed or sideways. Override with `"portraitCameras": "driveway,hvac"` if detect sizes are missing. Popout uses a tall mpv window for those ids; dock uses a tall notch.
- Bar icon: white while Frigate answers a 5-minute `/api/version` ping; grey if not. Alerts still highlight the icon.
- MQTT is not required — `watch` polls Frigate `/api/events` (no event thumbnails) and reconnects on failure.
- Snapshot stills use unique files so the panel can refresh without Qt cache freeze.
- Notification clicks (`viewerCommand`) may only run `xdg-open`, `imv`, `mpv`, `loupe`, `eog`, `feh`, or `qimgv`. Other values fall back to `xdg-open`.
- Do not commit Frigate tokens or LAN credentials; keep them in `~/.config/frigate-cam/`.

## License

MIT
