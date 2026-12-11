#!/usr/bin/env bash
# 发版前自检：任何一项失败都不许打 tag。
# 用法：./scripts/preflight.sh
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
FAIL=0

red()  { printf '\033[31m❌ %s\033[0m\n' "$1"; FAIL=1; }
ok()   { printf '\033[32m✅ %s\033[0m\n' "$1"; }
info() { printf '\033[36m→ %s\033[0m\n' "$1"; }

echo "===== 发版前自检 ====="

# 1) 工作区必须干净（没有未提交改动）
info "工作区状态"
if [ -n "$(git status --porcelain)" ]; then
  red "工作区有未提交改动，先提交再发版"
  git status --porcelain | head -10
else
  ok "工作区干净"
fi

# 2) 版本号：Info.plist 与 README 一致，且与上一个 tag 不同
info "版本一致性"
if [ -x ./scripts/check-readme.sh ]; then
  if ./scripts/check-readme.sh >/tmp/preflight_readme.log 2>&1; then
    ok "README 一致性检查通过"
  else
    red "README 一致性检查失败："
    tail -20 /tmp/preflight_readme.log
  fi
else
  red "缺少 scripts/check-readme.sh"
fi

VER=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist 2>/dev/null || echo "")
if [ -z "$VER" ]; then
  red "读不到 Info.plist 版本号"
else
  LAST_TAG=$(git describe --tags --abbrev=0 2>/dev/null || echo "")
  if [ "v$VER" = "$LAST_TAG" ]; then
    red "版本号 $VER 与最近 tag $LAST_TAG 相同，没有 bump"
  else
    ok "版本号 ${VER}（上个 tag：${LAST_TAG:-无}）"
  fi
fi

# 3) 编译（不打包，快速确认能过）
info "编译"
if ./scripts/build.sh >/tmp/preflight_build.log 2>&1; then
  ok "编译通过"
else
  red "编译失败："
  grep -E "error:" /tmp/preflight_build.log | head -10
fi

# 4) CHANGELOG 里有当前版本的条目
info "CHANGELOG"
if [ -f CHANGELOG.md ]; then
  if grep -q "v$VER" CHANGELOG.md; then
    ok "CHANGELOG 有 v$VER 条目"
  else
    red "CHANGELOG.md 里没有 v$VER"
  fi
else
  red "缺少 CHANGELOG.md"
fi

# 5) 确认没有把实验开关带上线
info "实验开关"
if grep -q "bypassVirtualFilter = true" Sources/ScrcpyDesk/LocalNetwork.swift 2>/dev/null; then
  red "LocalNetwork.swift 的 bypassVirtualFilter 还是 true，必须改回 false"
else
  ok "实验开关已关闭"
fi

echo
if [ $FAIL -ne 0 ]; then
  printf '\033[31m===== 自检未通过，不许打 tag =====\033[0m\n'
  exit 1
fi
printf '\033[32m===== 自检全部通过，可以打 tag =====\033[0m\n'
