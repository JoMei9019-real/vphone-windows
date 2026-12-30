#!/usr/bin/env bash
# Build the independent beta from the verified 0.6.1 runtime on Linux.
# Requires NSIS 3, 7-Zip, curl and sha256sum. No iOS image is involved.
set -euo pipefail
cd "$(dirname "$0")/.."
repo="$PWD"
mkdir -p _work dist
tmp=$(mktemp -d "$repo/_work/cellular.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
base=${1:-"$tmp/base.exe"}
if [[ $# == 0 ]]; then
    curl -fsSL --retry 2 -o "$base" https://github.com/atomsprout/vphone-windows/releases/download/v0.6.1/vphone-windows-0.6.1-setup.exe
fi
echo "4a728d53899d1038374fd5fb12263e884e3a2057c2357fe9bad00cdcf5db45b0  $base" | sha256sum -c -
pkg="$tmp/pkg"
"${SEVENZIP:-7z}" x -y "-o$pkg" "$base" >/dev/null
rm -rf "$pkg/"'$PLUGINSDIR'
test -f "$pkg/bin/qemu-system-aarch64.exe"
test "$(tr -d '\r\n' < "$pkg/VERSION")" = '0.6.1'
cp app/vphone{,-ctl,-make,-devices,-cellular}.ps1 CELLULAR.txt "$pkg/"
cp maker/vphone_make.py "$pkg/maker/"
out="$repo/dist/vphone-cellular-0.6.1-beta.2-setup.exe"
makensis -V2 "-DSRC=$pkg" "-DOUT=$out" -DVERSION=0.6.1 installer/vphone-windows.nsi
"${SEVENZIP:-7z}" t "$out" >/dev/null
sha256sum "$out"
update="$repo/dist/vphone-cellular-0.6.1-beta.2-update.exe"
makensis -V2 "-DSRC=$pkg" "-DOUT=$update" -DVERSION=0.6.1 -DUPDATE_ONLY installer/vphone-windows.nsi
"${SEVENZIP:-7z}" t "$update" >/dev/null
sha256sum "$update"
