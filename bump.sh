#!/bin/sh
# Point a package at a released version of its source.
#
#   ./bump.sh <package> <version> [owner/repo]
#
# Downloads the tag's source tarball, computes its sha256, and rewrites
# PKG_VERSION, PKG_RELEASE (reset to 1) and PKG_HASH in the package Makefile.
# <version> is the tag without the leading "v": ./bump.sh hostlog 1.0.4
set -eu

[ $# -ge 2 ] || { echo "usage: $0 <package> <version> [owner/repo]" >&2; exit 2; }
pkg=$1
ver=${2#v}
repo=${3:-kixorz/$pkg}

cd "$(dirname "$0")"
makefile=$(ls "net/$pkg/Makefile" "utils/$pkg/Makefile" 2>/dev/null | head -n 1 || true)
[ -n "$makefile" ] || { echo "no package named $pkg" >&2; exit 1; }

url="https://codeload.github.com/$repo/tar.gz/v$ver"
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
echo "fetching $url"
curl -fsSL "$url" -o "$tmp" || { echo "download failed: is v$ver tagged and pushed in $repo?" >&2; exit 1; }
hash=$(sha256sum "$tmp" 2>/dev/null | cut -d' ' -f1 || true)
[ -n "$hash" ] || hash=$(shasum -a 256 "$tmp" | cut -d' ' -f1)

# sed -i differs between GNU and BSD, so go through a temp file.
sed -e "s/^PKG_VERSION:=.*/PKG_VERSION:=$ver/" \
    -e "s/^PKG_RELEASE:=.*/PKG_RELEASE:=1/" \
    -e "s/^PKG_HASH:=.*/PKG_HASH:=$hash/" \
    "$makefile" > "$makefile.new"
mv "$makefile.new" "$makefile"
echo "$makefile: version $ver, sha256 $hash"
