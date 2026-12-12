#!/bin/bash
# 发版前检查 README 与现实是否一致（用户 2026-12-04 定的规矩）
# 用法：scripts/check-readme.sh        # 有不一致时退出码 1
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
README="$ROOT/README.md"
PLIST="$ROOT/Resources/Info.plist"
FAIL=0

say() { printf "%s\n" "${1:-}"; }
bad() { printf "❌ %s\n" "${1:-}"; FAIL=1; }
warn() { printf "⚠️  %s\n" "${1:-}"; }

PLIST_VER=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST" 2>/dev/null)
README_VER=$(grep -m1 -oE '\*\*v[0-9]+\.[0-9]+\.[0-9]+\*\*' "$README" | tr -d '*v')

say "== 版本一致性"
if [ "$PLIST_VER" = "$README_VER" ]; then
  say "   Info.plist ${PLIST_VER} = README ${README_VER} ✓"
else
  bad "Info.plist 是 ${PLIST_VER}，README 头写的是 ${README_VER}"
fi

say
say "== 更新日志（CHANGELOG.md）"
CHANGELOG="$ROOT/CHANGELOG.md"
if [ ! -f "$CHANGELOG" ]; then
  bad "缺少 CHANGELOG.md（2026-12-05 起更新日志移出 README）"
elif grep -q "### v${PLIST_VER}" "$CHANGELOG"; then
  if grep -A3 "### v${PLIST_VER}" "$CHANGELOG" | grep -q "（待填）"; then
    bad "v${PLIST_VER} 的更新日志还是占位符（待填）"
  else
    say "   v${PLIST_VER} 已有内容 ✓"
  fi
else
  bad "CHANGELOG.md 里没有 ### v${PLIST_VER} 这一节"
fi
# README 里要指向它
if grep -q "CHANGELOG.md" "$README"; then
  say "   README 已链接 CHANGELOG ✓"
else
  bad "README 没有链接到 CHANGELOG.md"
fi

# 更新日志里写的是历史，不参与"当前说法"的判断
BODY="$ROOT/.readme-body.tmp"
awk '/^## 更新日志/{exit} {print}' "$README" > "$BODY"
trap 'rm -f "$BODY"' EXIT

say
say "== 可疑的过时表述（需要人眼确认）"
# 这些词出现即提醒：可能忘了跟进功能变化
PATTERN='不支持|暂不支持|仅 Apple Silicon|仅支持 Apple|无法|尚未|待实现|TODO|待填'
HITS=$(grep -nE "$PATTERN" "$BODY" | head -12)
if [ -n "$HITS" ]; then
  while IFS= read -r line; do warn "$line"; done <<< "$HITS"
  say "   ↑ 逐条确认：这些限制现在是否仍然成立"
else
  say "   没发现可疑表述 ✓"
fi

say
say "== 架构陈述一致性"
ARM=$(grep -c "Apple Silicon" "$BODY")
X86=$(grep -c "x86_64\|Intel" "$BODY")
NOTSUP=$(grep -cE "仅 Apple Silicon|不支持 Intel|Intel.*不支持" "$BODY")
say "   提到 Apple Silicon: $ARM 处；Intel/x86_64: $X86 处"
if [ "$NOTSUP" -gt 0 ]; then
  bad "README 里还有「不支持 Intel」类表述，但当前已发布 x86_64 包"
fi

say
say "== 下载链接是否与实际产物对应"
for a in arm64 x86_64; do
  if grep -q "ScrcpyDesk-macos-$a.zip" "$README"; then
    say "   $a 包链接 ✓"
  else
    bad "README 里没有 $a 包的下载链接"
  fi
done

say
say "== 界面文案与实现是否对得上（需要人眼确认，不算失败）"
# 2026-12-12 起界面只显示 IP、不再显示端口；文档里若还写「xxx:5555」当界面文案就是过时的。
# 只查「给人看的界面描述」，`adb tcpip 5555` 这类原理说明不算。
UI_HITS=$(grep -rnE "已连接 [0-9.]+\.[0-9.x]+:5555|已连上 [0-9.]+\.[0-9.x]+:5555" "$README" "$ROOT/docs" 2>/dev/null | head -10)
if [ -n "$UI_HITS" ]; then
  while IFS= read -r line; do warn "$line"; done <<< "$UI_HITS"
  say "   ↑ 界面已不显示端口，这些描述要跟着改"
else
  say "   没发现过时的界面地址描述 ✓"
fi

say
if [ "$FAIL" -eq 0 ]; then say "✅ 检查通过"; else say "❌ 存在问题，修完再推"; fi
exit "$FAIL"
