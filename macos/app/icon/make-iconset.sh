#!/bin/bash
# Draws AppIcon.iconset from the two SVG files. Needs Google Chrome (CHROME may name its program).
# Run it only after changing the icon; install-app.sh uses the finished pictures.
set -euo pipefail
cd "$(dirname "$0")"
CHROME=${CHROME:-google-chrome}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir -p AppIcon.iconset
draw() {  # svg pixels name
  printf '<body style="margin:0"><img src="file://%s" style="display:block;width:%spx;height:%spx">' "$PWD/$1" "$2" "$2" > "$WORK/page.html"
  "$CHROME" --headless --disable-gpu --user-data-dir="$WORK/profile" --hide-scrollbars --force-device-scale-factor=1 \
    --default-background-color=00000000 --window-size="$2,$2" --screenshot="$PWD/AppIcon.iconset/$3.png" \
    "file://$WORK/page.html" 2>/dev/null
}
draw AppIcon-small.svg 16 icon_16x16
draw AppIcon-small.svg 32 icon_16x16@2x
draw AppIcon-small.svg 32 icon_32x32
draw AppIcon.svg 64 icon_32x32@2x
for size in 128 256 512; do
  draw AppIcon.svg $size icon_${size}x$size
  draw AppIcon.svg $((size * 2)) icon_${size}x$size@2x
done
