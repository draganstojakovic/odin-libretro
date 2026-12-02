#!/usr/bin/env bash
# Runs the test suite for Windows x64 on Linux: cross-builds the test exe and the C fixtures, then runs
# the exe under Wine in a fresh private Windows 10 prefix.
#
# Everything lives in build-wine/ (wiped on every run, Wine prefix included). Needs wine, clang, lld-link,
# odin, python3 and a folder with the Microsoft CRT and Windows SDK libraries and headers, as made by
# xwin (`xwin splat`): RETRO_WINDOWS_MSVC (default: ~/.local/share/rondo-windows-toolchain/msvc).
#
# Wine is not Windows, but it runs the real Windows loader path (LoadLibrary) and the Windows C ABI.

set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
MSVC=${RETRO_WINDOWS_MSVC:-$HOME/.local/share/rondo-windows-toolchain/msvc}
OUT=$ROOT/build-wine

if [[ ! -d $MSVC/crt/lib || ! -d $MSVC/sdk/lib ]]; then
    echo "No Windows CRT/SDK libraries at $MSVC. Set RETRO_WINDOWS_MSVC to an xwin 'splat' output folder." >&2
    exit 1
fi
for tool in wine wineboot wineserver winepath clang lld-link odin python3; do
    command -v "$tool" >/dev/null || { echo "Missing: $tool" >&2; exit 1; }
done

rm -rf "$OUT"
mkdir -p "$OUT/fixtures"

# Odin wants a Windows SDK root of the shape lld expects; build a tiny one from links (as shisen-game does).
SDK=$OUT/sysroot
MSVC_VERSION=14.44.0
SDK_VERSION=10.0.26100.0
KITS=$SDK/Windows\ Kits/10
mkdir -p "$SDK/VC/Tools/MSVC/$MSVC_VERSION/lib" "$SDK/VC/Tools/MSVC/$MSVC_VERSION/include" \
    "$KITS/Lib/$SDK_VERSION/um" "$KITS/Lib/$SDK_VERSION/ucrt" \
    "$KITS/Include/$SDK_VERSION/um" "$KITS/Include/$SDK_VERSION/ucrt"
ln -s "$MSVC/crt/lib/x86_64" "$SDK/VC/Tools/MSVC/$MSVC_VERSION/lib/x64"
ln -s "$MSVC/sdk/lib/um/x86_64" "$KITS/Lib/$SDK_VERSION/um/x64"
ln -s "$MSVC/sdk/lib/ucrt/x86_64" "$KITS/Lib/$SDK_VERSION/ucrt/x64"
touch "$SDK/VC/Tools/MSVC/$MSVC_VERSION/include/stdlib.h" \
    "$KITS/Include/$SDK_VERSION/um/windows.h" "$KITS/Include/$SDK_VERSION/ucrt/stdlib.h"

LIBS="/libpath:$MSVC/crt/lib/x86_64 /libpath:$MSVC/sdk/lib/um/x86_64 /libpath:$MSVC/sdk/lib/ucrt/x86_64"

echo "== building the test exe (windows_amd64)"
(cd "$ROOT" && odin build retro -build-mode:test \
    -target:windows_amd64 -linker:lld -windows-sdk-root:"$SDK" \
    -vet-unused-imports -define:ODIN_TEST_THREADS=1 \
    -extra-linker-flags:"$LIBS" -out:"$OUT/retro_test.exe")

echo "== building the C fixtures with clang for x86_64-pc-windows-msvc"
CC="clang --target=x86_64-pc-windows-msvc -fuse-ld=lld -Wno-everything \
 -isystem $MSVC/crt/include -isystem $MSVC/sdk/include/ucrt -isystem $MSVC/sdk/include/um -isystem $MSVC/sdk/include/shared \
 -Xlinker /libpath:$MSVC/crt/lib/x86_64 -Xlinker /libpath:$MSVC/sdk/lib/um/x86_64 -Xlinker /libpath:$MSVC/sdk/lib/ucrt/x86_64"
python3 "$ROOT/tools/build_c_fixtures.py" --windows --out "$OUT/fixtures" --cc "$CC"

echo "== running under Wine (fresh prefix)"
export WINEPREFIX=$OUT/prefix
export WINEARCH=win64
export WINEDLLOVERRIDES="mscoree,mshtml="
export WINEDEBUG=${WINEDEBUG:-err+all,fixme-all}
trap 'wineserver -k 2>/dev/null || true' EXIT
wineboot --init >/dev/null 2>&1
wineserver -w
winecfg /v win10 >/dev/null 2>&1
wineserver -w
echo "Wine prefix: $WINEPREFIX ($(wine cmd /c ver 2>/dev/null | tr -d '\r' | grep -i windows))"

export RETRO_FIXTURES
RETRO_FIXTURES=$(winepath -w "$OUT/fixtures")
cd "$OUT"
status=0
wine retro_test.exe 2>&1 | tee "$OUT/test.log" || status=$?
status=${PIPESTATUS[0]}
if [[ $status -ne 0 ]] || ! grep -q "successful" "$OUT/test.log"; then
    echo "Windows test run FAILED (exit $status)" >&2
    exit 1
fi
echo "Windows test run OK"
