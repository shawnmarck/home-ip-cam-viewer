# home-ip-cam-viewer

Omarchy bar widget for [Frigate](https://frigate.video/) cameras — inspired by
[omarchy-unifi-protect](https://github.com/jankeesvw/omarchy-unifi-protect).

![Panel preview](preview.jpg)

One quiet camera icon in the bar. Click for an Omarchy-styled panel (large live
view + thumbnails + recent alert stills). Idle stays cheap (event poll only).
Live decode runs only while the panel is open, or while a **pinned** float is up
(package-wait mode).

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
{ "id": "shawnmarck.frigate-cameras", "host": "192.168.1.1", "port": 8971 }
```

Defaults assume Frigate HTTP on port **8971** and go2rtc RTSP on **8554**. Override
`host`, `port`, and `rtspPort` for your LAN.

Optional auth token (if Frigate requires it):

```bash
mkdir -p ~/.config/frigate-cam
(umask 077; printf '%s\n' "YOUR_TOKEN" > ~/.config/frigate-cam/token)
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
./bin/frigate-cam unpin
./bin/frigate-cam --host 192.168.1.1 watch
```

## Requirements

- Omarchy with `omarchy-shell` (Quickshell)
- `curl`, `python3`, `mpv`
- Optional: ImageMagick (`convert`) for smaller archive frames, `libnotify`

## Notes

- Live view uses go2rtc **sub** streams (`<camera>_sub`) when available.
- MQTT is not required — `watch` polls Frigate `/api/events`.
- Do not commit Frigate tokens or LAN credentials; keep them in `~/.config/frigate-cam/`.

## License

MIT
