#!/bin/bash
# 一次性把版本号改齐：Info.plist（短版本 + build）、README 版本头、CHANGELOG 占位
# 用法：scripts/bump.sh 0.8.0 [build号]
#   - 不传 build 号则自动 +1
#   - 只改版本相关字段，不动代码
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VER="${1:-}"
BUILD_ARG="${2:-}"

if [ -z "$VER" ]; then
  echo "用法: scripts/bump.sh <x.y.z> [build号]"
  echo "当前: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Resources/Info.plist" 2>/dev/null) (build $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$ROOT/Resources/Info.plist" 2>/dev/null))"
  exit 1
fi

if ! [[ "$VER" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "❌ 版本号要形如 1.2.3，收到的是: $VER"
  exit 1
fi

PLIST="$ROOT/Resources/Info.plist"
README="$ROOT/README.md"
CHANGELOG="$ROOT/CHANGELOG.md"
CUR_VER=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")
CUR_BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")
NEW_BUILD="${BUILD_ARG:-$((CUR_BUILD + 1))}"

echo "== 版本: $CUR_VER ($CUR_BUILD)  →  $VER ($NEW_BUILD)"

/usr/libexec/PlistBuddy \
  -c "Set :CFBundleShortVersionString $VER" \
  -c "Set :CFBundleVersion $NEW_BUILD" \
  "$PLIST"
echo "  ✓ Info.plist"

python3 - "$README" "$VER" <<'PY'
import re, sys
path, ver = sys.argv[1], sys.argv[2]
s = open(path, encoding='utf-8').read()
orig = s
# README 顶部版本行：**v0.7.0** · macOS 上的 ...
s = re.sub(r'\*\*v[0-9]+\.[0-9]+\.[0-9]+\*\*', f'**v{ver}**', s, count=1)
open(path, 'w', encoding='utf-8').write(s)
print("  ✓ README 版本头" + ("" if s != orig else "（无需改动）"))
PY

# 更新日志 2026-12-05 起移出 README，占位小节写进 CHANGELOG.md
python3 - "$CHANGELOG" "$VER" <<'PY'
import re, sys, os
path, ver = sys.argv[1], sys.argv[2]
if not os.path.exists(path):
    print("  ⚠️  找不到 CHANGELOG.md，跳过")
    sys.exit(0)
s = open(path, encoding='utf-8').read()
if f'### v{ver}' in s:
    print(f"  ✓ CHANGELOG 已有 v{ver}（无需改动）")
else:
    s = re.sub(r'(### v[0-9]+\.[0-9]+\.[0-9]+)',
               lambda m: f'### v{ver}\n\n- （待填）\n\n' + m.group(1), s, count=1)
    open(path, 'w', encoding='utf-8').write(s)
    print(f"  ✓ CHANGELOG 已插入 v{ver} 占位")
PY

echo
echo "== 校验"
echo "  Info.plist : $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST") ($(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST"))"
echo "  README 头  : $(grep -m1 -oE '\*\*v[0-9.]+\*\*' "$README")"
echo "  CHANGELOG  : $(grep -m1 -oE '### v[0-9.]+' "$CHANGELOG" 2>/dev/null || echo '缺失')"
echo
echo "下一步："
echo "  1) 补 CHANGELOG.md 里 v${VER} 的内容，再把摘要加到 README 的「更新日志」小节"
echo "  2) ./scripts/build.sh && ./scripts/install.sh"
echo "  3) 换 docs/screenshot-<版本>.png（界面有变化时，用用户自己的截图，并更新 README 链接）"
echo "  4) git tag -a v${VER} -m \"Scrcpy Desk v${VER}\" && git push && git push origin v${VER}"