#!/usr/bin/env bash
# Sync this repo into ~/.config/omarchy/plugins/shawnmarck.frigate-cameras
# (Omarchy rejects symlinks inside plugin folders.)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
DST="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/shawnmarck.frigate-cameras"
mkdir -p "$(dirname "$DST")"
rsync -a --delete \
  --exclude '.git/' \
  --exclude 'PLAN.md' \
  --exclude '.probe*' \
  --exclude '*.jpg' \
  --include 'preview.jpg' \
  --exclude 'install.sh' \
  "$ROOT/" "$DST/"
chmod 755 "$DST/bin/frigate-cam" "$DST/bin/frigate_http.py"
omarchy plugin validate "$DST"
echo "Installed to $DST"
echo "Enable with: omarchy plugin enable shawnmarck.frigate-cameras"
echo "Then: omarchy restart shell"
