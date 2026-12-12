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
osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
sleep 1
pkill -f "MacOS/ScrcpyDesk" 2>/dev/null || true
sleep 1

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
