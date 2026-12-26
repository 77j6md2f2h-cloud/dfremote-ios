#!/bin/bash
# 把编译好的 DFAgentProbe.dylib 打成 rootless deb（Dopamine / ellekit 用）
# 用法：bash scripts/build_probe_deb.sh <dylib 路径>
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DYLIB="${1:-}"
if [ -z "$DYLIB" ]; then
  DYLIB=$(find "$ROOT/build/Build/Products/Release-iphoneos" -maxdepth 1 -name "DFAgentProbe.dylib" | head -1)
fi
[ -n "$DYLIB" ] && [ -f "$DYLIB" ] || { echo "找不到 DFAgentProbe.dylib"; exit 1; }
echo "dylib: $DYLIB"

WORK="$ROOT/build/debwork"
rm -rf "$WORK"
mkdir -p "$WORK/data/var/jb/Library/MobileSubstrate/DynamicLibraries"
mkdir -p "$WORK/ctrl"

LIBDIR="$WORK/data/var/jb/Library/MobileSubstrate/DynamicLibraries"
cp "$DYLIB" "$LIBDIR/DFAgentProbe.dylib"
cp "$ROOT/Probe/DFAgentProbe.plist" "$LIBDIR/DFAgentProbe.plist"
cp "$ROOT/Probe/control" "$WORK/ctrl/control"

# 签个 ad-hoc 名（越狱环境一般不校验，签了更保险）
codesign --force --sign - "$LIBDIR/DFAgentProbe.dylib" 2>/dev/null || echo "codesign 跳过"

find "$WORK" -name '._*' -delete
find "$WORK" -name '.DS_Store' -delete

OUT="$ROOT/DFAgentProbe-v0.1.deb"
rm -f "$OUT"
# 用 Python 直接写 ar 格式：macOS 的 ar 会插符号表，dpkg 不认
python3 "$ROOT/scripts/make_deb.py" "$ROOT/Probe/control" "$WORK/data" "$OUT"
dpkg-deb -I "$OUT" >/dev/null 2>&1 && echo "deb 校验通过" || echo "deb 校验未跑（设备上没有 dpkg-deb 也正常）"
ls -lh "$OUT"
echo "===== control ====="
cat "$WORK/ctrl/control"
