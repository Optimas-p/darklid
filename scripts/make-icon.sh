#!/bin/bash
# Renders Resources/AppIcon.svg into Resources/AppIcon.icns (needs Google Chrome for SVG rendering).
# Run only when the icon artwork changes; the build uses the committed AppIcon.icns.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
[ -x "$CHROME" ] || { echo "Error: Google Chrome is required to render the SVG" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/icon.html" <<HTML_EOF
<!DOCTYPE html><html><head><style>html,body{margin:0;background:transparent}img{display:block;width:1024px;height:1024px}</style></head>
<body><img src="file://$ROOT/Resources/AppIcon.svg"></body></html>
HTML_EOF

"$CHROME" --headless=new --disable-gpu --hide-scrollbars --allow-file-access-from-files \
    --default-background-color=00000000 --force-device-scale-factor=1 --window-size=1024,1024 \
    --screenshot="$WORK/icon_1024.png" "file://$WORK/icon.html" >/dev/null 2>&1

SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$WORK/icon_1024.png" --out "$SET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$WORK/icon_1024.png" --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$ROOT/Resources/AppIcon.icns"
cp "$WORK/icon_1024.png" "$ROOT/build/AppIcon-preview.png" 2>/dev/null || true
echo "Icon: $ROOT/Resources/AppIcon.icns"
