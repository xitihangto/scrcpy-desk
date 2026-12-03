#!/bin/bash
# 用 Resources/icon.svg 生成 Resources/AppIcon.icns
# 依赖：Google Chrome（headless 渲染 SVG，精确 1024×1024 透明背景）+ sips + iconutil
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SVG="$ROOT/Resources/icon.svg"
OUT="$ROOT/Resources/AppIcon.icns"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
TMP="$(mktemp -d)"
SET="$TMP/AppIcon.iconset"

[ -f "$SVG" ] || { echo "缺少 $SVG"; exit 1; }
[ -x "$CHROME" ] || { echo "需要 Google Chrome 来渲染 SVG"; exit 1; }

mkdir -p "$SET"
echo "== 渲染 SVG → 1024 PNG"
"$CHROME" --headless=new --disable-gpu --hide-scrollbars \
  --default-background-color=00000000 \
  --screenshot="$TMP/base.png" --window-size=1024,1024 \
  "file://$SVG" >/dev/null 2>&1
sips -g pixelWidth "$TMP/base.png" | tail -1

echo "== 生成各尺寸"
for spec in "16 icon_16x16" "32 icon_16x16@2x" "32 icon_32x32" "64 icon_32x32@2x" \
            "128 icon_128x128" "256 icon_128x128@2x" "256 icon_256x256" \
            "512 icon_256x256@2x" "512 icon_512x512" "1024 icon_512x512@2x"; do
  set -- $spec
  size="$1"; name="$2"
  sips -z "$size" "$size" "$TMP/base.png" --out "$SET/$name.png" >/dev/null
done

echo "== 打包 icns"
iconutil -c icns "$SET" -o "$OUT"
rm -rf "$TMP"
echo "✅ 图标已生成: $OUT"
ls -lh "$OUT"
