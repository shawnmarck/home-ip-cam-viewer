# Hyprland rules for the camera **popout** (mpv float)

The bar panel **Pin** control is in-widget (keeps the Omarchy dropdown open).
These rules are only for the detached mpv popout window from **omarchy-frigate**.
Do not force `size 480 270` — portrait cameras pop out at 270x480.

Omarchy Lua (`~/.config/hypr/looknfeel.lua`):

```lua
o.window("^frigate-cam-popout:", { float = true, pin = true })
```

Classic hyprlang:

```
windowrule = float, title:^(frigate-cam-popout:.*)$
windowrule = pin, title:^(frigate-cam-popout:.*)$
windowrule = move 100%-504 100%-318, title:^(frigate-cam-popout:.*)$
```
