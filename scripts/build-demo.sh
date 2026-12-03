#!/bin/bash
# 生成一个独立的演示用 app（不影响已安装的正式版）：
# 两台模拟设备 + 一台未授权，所有真实 adb/写盘动作都被禁用
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/dist/ScrcpyDesk.app"
DEMO="$ROOT/dist/ScrcpyDesk-Demo.app"

[ -d "$SRC" ] || { echo "先跑 scripts/build.sh"; exit 1; }

rm -rf "$DEMO"
ditto "$SRC" "$DEMO"

/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier com.linqin.scrcpydesk.demo' "$DEMO/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleName Scrcpy Desk Demo' "$DEMO/Contents/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :CFBundleDisplayName Scrcpy Desk Demo' "$DEMO/Contents/Info.plist"

codesign --force --deep --sign - "$DEMO" >/dev/null 2>&1 || true
echo "✅ 演示版: $DEMO"
echo "   启动: open \"$DEMO\" --args --demo-two"
