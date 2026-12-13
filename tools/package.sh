#!/bin/sh
# Usage: tools/package.sh TAG OUTDIR. Builds the drop-in release archives and SHA256SUMS.txt in OUTDIR.
set -eu
tag=${1:?tag}; out=${2:?outdir}
case $tag in *[!A-Za-z0-9._-]*|'') echo "bad tag: $tag" >&2; exit 1;; esac
name=odin-libretro-$tag
mkdir -p "$out"
out=$(cd "$out" && pwd)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
d=$stage/$name
mkdir -p "$d/retro" "$d/examples" "$d/third_party"
for f in constants enums structs callbacks loader helpers; do cp "retro/$f.odin" "$d/retro/"; done
cp -r examples/minimal "$d/examples/"
cp README.md LICENSE "$d/"
cp third_party/LIBRETRO.txt "$d/third_party/"
(cd "$stage" && tar --sort=name --owner=0 --group=0 --numeric-owner -czf "$out/$name.tar.gz" "$name" && zip -qr -X "$out/$name.zip" "$name")
(cd "$out" && sha256sum "$name.tar.gz" "$name.zip" > SHA256SUMS.txt)
