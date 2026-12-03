#!/bin/bash
# 拉取 scrcpy 二进制到 vendor/bin（不进 git，保证仓库轻量）
#
# 用法：
#   scripts/fetch-scrcpy.sh                 # 从本机已有的 scrcpy 目录复制
#   scripts/fetch-scrcpy.sh /path/to/scrcpy-vX.Y.Z  # 指定目录
#   scripts/fetch-scrcpy.sh --download      # 从 GitHub release 下载（需网络）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/vendor/bin"
VERSION="${SCRCPY_VERSION:-3.3.3}"

copy_from() {
  local src="$1"
  for f in scrcpy adb scrcpy-server; do
    [ -f "$src/$f" ] || { echo "缺少 $src/$f"; exit 1; }
  done
  mkdir -p "$DEST"
  cp -f "$src/scrcpy" "$src/adb" "$src/scrcpy-server" "$DEST/"
  [ -f "$src/icon.png" ] && cp -f "$src/icon.png" "$DEST/" || true
  chmod 755 "$DEST/scrcpy" "$DEST/adb"
  echo "✅ 已复制到 $DEST"
  ls -1 "$DEST"
}

case "${1:-}" in
  --download)
    tmp=$(mktemp -d)
    url="https://github.com/Genymobile/scrcpy/releases/download/v$VERSION/scrcpy-macos-aarch64-v$VERSION.tar.gz"
    echo "下载 $url"
    curl -L --fail -o "$tmp/s.tar.gz" "$url"
    tar -xzf "$tmp/s.tar.gz" -C "$tmp"
    copy_from "$tmp/scrcpy-macos-aarch64-v$VERSION"
    rm -rf "$tmp"
    ;;
  "")
    for cand in \
      "$ROOT/../scrcpy-macos-aarch64-v$VERSION" \
      "$ROOT/../../scrcpy-macos-aarch64-v$VERSION" \
      "$HOME/Downloads/安卓投屏/scrcpy-macos-aarch64-v$VERSION"; do
      if [ -x "$cand/scrcpy" ]; then copy_from "$cand"; exit 0; fi
    done
    echo "没找到本地 scrcpy 目录，请指定路径或用 --download"; exit 1
    ;;
  *)
    copy_from "$1"
    ;;
esac
