#!/bin/bash
# 拉取 scrcpy 二进制到 vendor/<arch>（不进 git，保证仓库轻量）
#
# 用法：
#   scripts/fetch-scrcpy.sh                          # 默认 arm64，从本机已有的 scrcpy 目录复制
#   scripts/fetch-scrcpy.sh --arch x86_64            # Intel
#   scripts/fetch-scrcpy.sh --arch both              # 两个架构都准备
#   scripts/fetch-scrcpy.sh --download               # 从 GitHub release 下载（需网络）
#   scripts/fetch-scrcpy.sh --arch x86_64 --download
#   scripts/fetch-scrcpy.sh /path/to/scrcpy-vX.Y.Z   # 指定本地目录（必须是对应架构的）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${SCRCPY_VERSION:-5.0.1}"
# 2026-12-18 用户定：改用官方包自带的 adb（5.0.1 → adb 37.0.1），与 scrcpy 同包同构建。
# 官方发布包本来就自带 adb，不再单独去 3.3.3 包拉旧版 36.0.0。
ARCH="arm64"
MODE="local"
SRC_DIR=""

while [ $# -gt 0 ]; do
  case "$1" in
    --download) MODE="download" ;;
    --arch) shift; ARCH="${1:-}" ;;
    --arch=*) ARCH="${1#--arch=}" ;;
    -*) echo "未知参数: $1"; exit 1 ;;
    *) SRC_DIR="$1" ;;
  esac
  shift
done

case "$ARCH" in
  arm64|aarch64) ARCH="arm64"; DIST_SUFFIX="aarch64" ;;
  x86_64|x64|intel) ARCH="x86_64"; DIST_SUFFIX="x86_64" ;;
  both) DIST_SUFFIX="both" ;;
  *) echo "不支持的架构: $ARCH（可选 arm64 / x86_64 / both）"; exit 1 ;;
esac

copy_from() {
  local src="$1" dest="$2"
  for f in scrcpy adb scrcpy-server; do
    [ -f "$src/$f" ] || { echo "缺少 $src/$f"; exit 1; }
  done
  mkdir -p "$dest"
  cp -f "$src/scrcpy" "$src/adb" "$src/scrcpy-server" "$dest/"
  [ -f "$src/disconnected.png" ] && cp -f "$src/disconnected.png" "$dest/" || true
  [ -f "$src/icon.png" ] && cp -f "$src/icon.png" "$dest/" || true
  chmod 755 "$dest/scrcpy" "$dest/adb"
  echo "✅ $(basename "$dest"): $(file "$dest/scrcpy" | sed 's/.*: //' | cut -d, -f1)"
}

fetch_one() {
  local arch="$1" suffix="$2"
  local dest="$ROOT/vendor/$arch"
  if [ "$MODE" = "download" ]; then
    local tmp; tmp=$(mktemp -d)
    local url="https://github.com/Genymobile/scrcpy/releases/download/v$VERSION/scrcpy-macos-$suffix-v$VERSION.tar.gz"
    echo "下载 $url"
    curl -L --fail -o "$tmp/s.tar.gz" "$url"
    tar -xzf "$tmp/s.tar.gz" -C "$tmp"
    local src="$tmp/scrcpy-macos-$suffix-v$VERSION"
    mkdir -p "$dest"
    # scrcpy 与 adb 都取自同一个官方包（官方配对版本，不混用别的版本）
    for f in scrcpy adb scrcpy-server disconnected.png; do
      [ -f "$src/$f" ] || { echo "缺少 $src/$f"; exit 1; }
      cp -f "$src/$f" "$dest/"
    done
    [ -f "$src/icon.png" ] && cp -f "$src/icon.png" "$dest/" || true
    chmod 755 "$dest/scrcpy" "$dest/adb" "$dest/scrcpy-server"
    echo "✅ $(basename "$dest"): scrcpy ${VERSION}（含官方自带 adb）"
    rm -rf "$tmp"
    return
  fi
  if [ -n "$SRC_DIR" ]; then copy_from "$SRC_DIR" "$dest"; return; fi
  for cand in "$ROOT/../scrcpy-macos-$suffix-v$VERSION" "$ROOT/../../scrcpy-macos-$suffix-v$VERSION"; do
    if [ -x "$cand/scrcpy" ]; then copy_from "$cand" "$dest"; return; fi
  done
  echo "没找到本地 scrcpy 目录（$suffix），请指定路径或用 --download"
  exit 1
}

if [ "$DIST_SUFFIX" = "both" ]; then
  fetch_one arm64 aarch64
  fetch_one x86_64 x86_64
else
  fetch_one "$ARCH" "$DIST_SUFFIX"
fi

echo
echo "vendor 目录："
ls -1 "$ROOT/vendor"
