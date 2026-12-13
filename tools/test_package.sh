#!/usr/bin/env bash
# Builds the release archives with tools/package.sh and proves they are exact, intact and compile standalone.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
ODIN=${ODIN:-odin}
tag=v0.0.0-test
name=odin-libretro-$tag

for bad in "" "../escape" "bad tag"; do
	if tools/package.sh "$bad" "$T/bad" 2>/dev/null; then
		echo "package.sh accepted invalid tag '$bad'" >&2
		exit 1
	fi
done

tools/package.sh "$tag" "$T/out"
(cd "$T/out" && sha256sum -c SHA256SUMS.txt)

for f in constants enums structs callbacks loader helpers; do echo "$name/retro/$f.odin"; done >"$T/manifest"
printf '%s\n' "$name/examples/minimal/main.odin" "$name/README.md" "$name/LICENSE" "$name/third_party/LIBRETRO.txt" >>"$T/manifest"
sort -o "$T/manifest" "$T/manifest"

tar -tzf "$T/out/$name.tar.gz" | grep -v '/$' | sort >"$T/tar.lst"
unzip -Z1 "$T/out/$name.zip" | grep -v '/$' | sort >"$T/zip.lst"
diff -u "$T/manifest" "$T/tar.lst"
diff -u "$T/manifest" "$T/zip.lst"

mkdir "$T/ex"
tar -xzf "$T/out/$name.tar.gz" -C "$T/ex"
pkg=$T/ex/$name
"$ODIN" check "$pkg/examples/minimal" -collection:odin-libretro="$pkg" -vet -strict-style
"$ODIN" build "$pkg/examples/minimal" -collection:odin-libretro="$pkg" -vet -strict-style -out:"$T/minimal_bin"
test -x "$T/minimal_bin"
echo "package-check OK"
