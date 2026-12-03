#!/usr/bin/env bash
# Dựng lại icon từ SVG nguồn trong Resources/Icon (cần rsvg-convert: brew install librsvg).
# Kết quả được commit sẵn (Resources/AppIcon.icns, Resources/MenuBarIcon*.png) nên build-app.sh
# không cần rsvg-convert; chỉ chạy lại script này khi sửa SVG.
set -euo pipefail
cd "$(dirname "$0")/.."
SRC=Resources/Icon
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  rsvg-convert -w "$size" -h "$size" "$SRC/AppIcon.svg" -o "$ICONSET/icon_${size}x${size}.png"
  rsvg-convert -w $((size * 2)) -h $((size * 2)) "$SRC/AppIcon.svg" -o "$ICONSET/icon_${size}x${size}@2x.png"
done
iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns

# Icon thanh menu: 18pt, kèm bản @2x/@3x.
rsvg-convert -w 18 -h 18 "$SRC/MenuBarIcon.svg" -o Resources/MenuBarIcon.png
rsvg-convert -w 36 -h 36 "$SRC/MenuBarIcon.svg" -o Resources/MenuBarIcon@2x.png
rsvg-convert -w 54 -h 54 "$SRC/MenuBarIcon.svg" -o Resources/MenuBarIcon@3x.png
echo "Icons written to Resources/"
