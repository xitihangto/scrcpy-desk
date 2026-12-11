#!/bin/bash
# 构建 ScrcpyDesk.app（不依赖 Xcode 工程，直接 swiftc）
#
# 用法：
#   scripts/build.sh                    # 默认 arm64
#   scripts/build.sh --arch x86_64      # Intel（在 Apple Silicon 上可交叉编译，产物靠 Rosetta 能跑）
#   scripts/build.sh --arch arm64
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARCH="arm64"

while [ $# -gt 0 ]; do
  case "$1" in
    --arch) shift; ARCH="${1:-}" ;;
    --arch=*) ARCH="${1#--arch=}" ;;
    *) echo "未知参数: $1"; usage; exit 1 ;;
  esac
  shift
done

case "$ARCH" in
  arm64|aarch64) ARCH="arm64" ;;
  x86_64|x64|intel) ARCH="x86_64" ;;
  *) echo "不支持的架构: ${ARCH}（可选 arm64 / x86_64）"; exit 1 ;;
esac

BUNDLE_NAME="ScrcpyDesk.app"
APP="$ROOT/dist/$BUNDLE_NAME"
BIN="$APP/Contents/MacOS"
RES="$APP/Contents/Resources"

# 外带二进制：优先 vendor/<arch>，兼容老的 vendor/bin
VENDOR="$ROOT/vendor/$ARCH"
[ -d "$VENDOR" ] || { [ -d "$ROOT/vendor/bin" ] && VENDOR="$ROOT/vendor/bin"; }
[ -x "$VENDOR/scrcpy" ] || { echo "缺少 $VENDOR/scrcpy，先跑 scripts/fetch-scrcpy.sh --arch ${ARCH}"; exit 1; }

# 架构自检：别把 arm64 的 scrcpy 打包进 x86_64 的 app
if ! file "$VENDOR/scrcpy" | grep -q "$ARCH"; then
  echo "❌ $VENDOR/scrcpy 的架构与 --arch $ARCH 不匹配："
  file "$VENDOR/scrcpy" | sed 's/^/   /'
  echo "   跑 scripts/fetch-scrcpy.sh --arch ${ARCH} 重新准备"
  exit 1
fi

rm -rf "$APP"
mkdir -p "$BIN" "$RES/bin"

echo "== 编译 Swift（${ARCH}）"
swiftc \
  -O -g \
  -swift-version 5 \
  -parse-as-library \
  -target "$ARCH-apple-macos15.0" \
  -o "$BIN/ScrcpyDesk" \
  $(find "$ROOT/Sources" -name '*.swift' | sort)

echo "== 打包资源"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
[ -f "$ROOT/Resources/AppIcon.icns" ] && cp "$ROOT/Resources/AppIcon.icns" "$RES/AppIcon.icns" || true
[ -f "$ROOT/Resources/icon.png" ] && cp "$ROOT/Resources/icon.png" "$RES/icon.png" || true
cp "$VENDOR/scrcpy" "$VENDOR/adb" "$VENDOR/scrcpy-server" "$RES/bin/"
[ -f "$VENDOR/icon.png" ] && cp "$VENDOR/icon.png" "$RES/bin/" || true
chmod 755 "$RES/bin/scrcpy" "$RES/bin/adb" "$RES/bin/scrcpy-server"

echo "== 签名（ad-hoc）"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "（签名失败，仍可直接运行）"

echo "✅ 构建完成: $APP"
echo "   架构: $(file "$BIN/ScrcpyDesk" | sed 's/.*: //' | cut -d, -f1)"
du -sh "$APP"

# 调试版（慢扫描）：只在 /Applications 生成，不进 dist、不进 git、不影响发版。
# 用途：把扫描拖到约 6 秒，让平时一闪而过的时序问题肉眼可见。
SLOW_APP="/Applications/ScrcpyDesk-slow.app"
if [ -w /Applications ]; then
  rm -rf "$SLOW_APP"
  cp -R "$APP" "$SLOW_APP"
  /usr/libexec/PlistBuddy -c "Set :CFBundleName ScrcpyDesk-slow" "$SLOW_APP/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName ScrcpyDesk-slow" "$SLOW_APP/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.xitihangto.ScrcpyDesk.slow" "$SLOW_APP/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :LSEnvironment dict" "$SLOW_APP/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :LSEnvironment:SLOW_SCAN_SECONDS string 6" "$SLOW_APP/Contents/Info.plist" 2>/dev/null || true
  codesign --force --deep -s - "$SLOW_APP" >/dev/null 2>&1 || true
  echo "   → ${SLOW_APP}（调试版·慢扫描，目标 6 秒）"
fi
