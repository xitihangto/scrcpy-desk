#!/bin/bash
# 构建 ScrcpyDesk.app（不依赖 Xcode 工程，直接 swiftc）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/ScrcpyDesk.app"
BIN="$APP/Contents/MacOS"
RES="$APP/Contents/Resources"

[ -x "$ROOT/vendor/bin/scrcpy" ] || { echo "先跑 scripts/fetch-scrcpy.sh"; exit 1; }

rm -rf "$APP"
mkdir -p "$BIN" "$RES/bin"

echo "== 编译 Swift"
swiftc \
  -O -g \
  -swift-version 5 \
  -parse-as-library \
  -target arm64-apple-macos13.0 \
  -o "$BIN/ScrcpyDesk" \
  $(find "$ROOT/Sources" -name '*.swift' | sort)

echo "== 打包资源"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
[ -f "$ROOT/Resources/AppIcon.icns" ] && cp "$ROOT/Resources/AppIcon.icns" "$RES/AppIcon.icns" || true
cp "$ROOT/vendor/bin/scrcpy" "$ROOT/vendor/bin/adb" "$ROOT/vendor/bin/scrcpy-server" "$RES/bin/"
[ -f "$ROOT/vendor/bin/icon.png" ] && cp "$ROOT/vendor/bin/icon.png" "$RES/bin/" || true
chmod 755 "$RES/bin/scrcpy" "$RES/bin/adb" "$RES/bin/scrcpy-server"

echo "== 签名（ad-hoc）"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "（签名失败，仍可直接运行）"

echo "✅ 构建完成: $APP"
du -sh "$APP"
