# windowrule for pinned Frigate float (mpv)
# Add under ~/.config/hypr/ (e.g. looknfeel.lua via hl.window or a hyprlang include).
#
# Hyprland 0.54+ / Omarchy Lua example:
#   o.window("^frigate-cam-pin:", { float = true, pin = true, opacity = 0.95 })
#
# Classic hyprlang:
#   windowrulev2 = float, title:^(frigate-cam-pin:.*)$
#   windowrulev2 = pin, title:^(frigate-cam-pin:.*)$
#   windowrulev2 = size 480 270, title:^(frigate-cam-pin:.*)$
#   windowrulev2 = move 100%-504 100%-318, title:^(frigate-cam-pin:.*)$
