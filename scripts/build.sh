#!/bin/bash
# 构建 ScrcpyDesk.app（不依赖 Xcode 工程，直接 swiftc）
#
# 用法：
#   scripts/build.sh                    # 默认 arm64
#   scripts/build.sh --arch x86_64      # Intel（在 Apple Silicon 上可交叉编译，产物靠 Rosetta 能跑）
#   scripts/build.sh --arch arm64
#   scripts/build.sh --no-plugin-sandbox  # 受限环境专用，见下方说明；正式发版不要用
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ARCH="arm64"

# 受限环境开关（默认关闭）。
# swiftc 会用 sandbox-exec 拉起 SwiftUI 宏插件，而 macOS 不允许沙箱内嵌套沙箱 ——
# 在已被沙箱化的环境里（受限终端、CI agent）编译会报：
#   sandbox-exec: sandbox_apply: Operation not permitted
#   external macro implementation type 'SwiftUIMacros.StateMacro' could not be found
# 此时加 --no-plugin-sandbox（或环境变量 SCRCPYDESK_NO_PLUGIN_SANDBOX=1），
# 让 swiftc 不沙箱化子进程即可正常编译。
# ⛔ 正式发版构建不得携带：不传参数时行为与改动前完全一致。
NO_PLUGIN_SANDBOX="${SCRCPYDESK_NO_PLUGIN_SANDBOX:-0}"

while [ $# -gt 0 ]; do
  case "$1" in
    --arch) shift; ARCH="${1:-}" ;;
    --arch=*) ARCH="${1#--arch=}" ;;
    --no-plugin-sandbox) NO_PLUGIN_SANDBOX=1 ;;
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
SANDBOX_ARG=""
if [ "$NO_PLUGIN_SANDBOX" = "1" ]; then
  SANDBOX_ARG="-disable-sandbox"
  echo "   ⚠️ 已关闭 swiftc 子进程沙箱（--no-plugin-sandbox，仅用于受限环境验证）"
fi
# $SANDBOX_ARG 有意不加引号：为空串时不应产生任何参数
swiftc \
  -O -g \
  $SANDBOX_ARG \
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

# scrcpy 5.0.1 的 SCRCPY_ICON_DIR（目录）：约定放 scrcpy.png（程序图标）+ disconnected.png（断线图标）
# ⚠️ 3.3.3 的 SCRCPY_ICON_PATH（单文件）在 5.0.1 已改名，不改就静默失效、图标退回默认安卓机器人
#
# ⛔ scrcpy.png **必须用 app 自己的图标**（$ROOT/Resources/icon.png），
#    不能用 $VENDOR/icon.png —— 那是 scrcpy 自带的**安卓机器人**，拿它当图标等于没换
#    （2026-12-16 用户真机发现的：第一版就是拷错了源，窗口图标一直是机器人）。
#    win 端 build.sh 从一开始就用 Resources/icon.png，是对的。
mkdir -p "$RES/icons"
[ -f "$ROOT/Resources/icon.png" ] && cp "$ROOT/Resources/icon.png" "$RES/icons/scrcpy.png" || true
[ -f "$VENDOR/disconnected.png" ] && cp "$VENDOR/disconnected.png" "$RES/icons/" || true

echo "== 签名（ad-hoc）"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "（签名失败，仍可直接运行）"

echo "✅ 构建完成: $APP"
echo "   架构: $(file "$BIN/ScrcpyDesk" | sed 's/.*: //' | cut -d, -f1)"
du -sh "$APP"

# 慢扫描调试：不再生成 slow.app（避免装错版本），改为启动参数：
#   open -a /Applications/ScrcpyDesk.app --args --slow-scan=6
