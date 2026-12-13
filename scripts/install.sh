#!/bin/bash
# 把构建好的 ScrcpyDesk.app 安装到 /Applications（不可写时退回 ~/Applications）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/dist/ScrcpyDesk.app"
NAME="ScrcpyDesk.app"
BUNDLE_ID="com.linqin.scrcpydesk"

[ -d "$SRC" ] || { echo "还没构建，先跑 scripts/build.sh"; exit 1; }

if [ -w /Applications ]; then
  DEST="/Applications/$NAME"
else
  DEST="$HOME/Applications/$NAME"
  mkdir -p "$HOME/Applications"
fi

echo "== 退出正在运行的实例"
# ⚠️ 顺序很重要：先让 app 自己优雅退出，**等它真的收尾完**再考虑 SIGTERM。
# app 退出时会跑 applicationWillTerminate → shutdownAndKillServer（关投屏 + 关 adb server），
# 多设备 / 网络卡的时候这段收尾可能超过 1 秒 —— 原来这里只 sleep 1 就 pkill，
# 会把收尾打断，**留下 adb server 残留在 5037**，还可能让别的电脑抢不到设备。
# 现在：优雅退出最多等 10 秒，真的退不掉才 SIGTERM 兜底，兜底后再等 5 秒。
osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
for _ in $(seq 1 50); do
  pgrep -f "MacOS/ScrcpyDesk" >/dev/null 2>&1 || break
  sleep 0.2
done

FORCED=0
if pgrep -f "MacOS/ScrcpyDesk" >/dev/null 2>&1; then
  echo "   优雅退出超过 10 秒，改用 SIGTERM 兜底"
  pkill -f "MacOS/ScrcpyDesk" 2>/dev/null || true
  FORCED=1
  for _ in $(seq 1 25); do
    pgrep -f "MacOS/ScrcpyDesk" >/dev/null 2>&1 || break
    sleep 0.2
  done
fi

if pgrep -f "MacOS/ScrcpyDesk" >/dev/null 2>&1; then
  echo "❌ 进程退不掉（可能卡死），已放弃安装，避免覆盖正在运行的应用" >&2
  exit 1
fi

# 只有**真的硬杀过**才清 adb server 残留 —— 优雅退出时 app 自己会关（shutdownAndKillServer）。
# ⛔ 不要无条件清：5037 上可能是 Android Studio / 别的工具的 adb server，
#    顺手杀掉会断掉用户其他设备的连接。
if [ "$FORCED" = "1" ] && lsof -nP -iTCP:5037 -sTCP:LISTEN >/dev/null 2>&1; then
  echo "   硬杀过且 5037 仍有 adb server 残留，清理中"
  pkill -f "adb.*server" 2>/dev/null || true
  sleep 0.5
fi

echo "== 拷贝到 $DEST"
rm -rf "$DEST"
ditto "$SRC" "$DEST"
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

echo "== 校验 dist 与 /Applications 严格一致"
SRC_SUM=$(shasum -a 256 "$SRC/Contents/MacOS/ScrcpyDesk" | awk '{print $1}')
DST_SUM=$(shasum -a 256 "$DEST/Contents/MacOS/ScrcpyDesk" | awk '{print $1}')
if [ "$SRC_SUM" = "$DST_SUM" ]; then
  echo "一致 ✅  $SRC_SUM"
else
  echo "❌ 不一致！dist=$SRC_SUM  已装=$DST_SUM" >&2
  exit 1
fi

echo "== 校验签名"
codesign --verify --deep --strict "$DEST" >/dev/null 2>&1 \
  && echo "签名校验通过" \
  || echo "（ad-hoc 签名校验未通过，仍可运行）"

echo "== 完成"
echo "   应用：$DEST"
echo "   版本：$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$DEST/Contents/Info.plist" 2>/dev/null || echo '?')"
