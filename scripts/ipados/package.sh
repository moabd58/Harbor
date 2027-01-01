#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
root="$PWD/src-tauri/ipados/build"
app="$root/iphoneos/Products/Harbor.app"
ipa="$root/Harbor-iPadOS-unsigned.ipa"
mkdir -p "$root"
stage=$(mktemp -d "$root/pack.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
rm -f "$ipa" "$ipa.sha256"
test -d "$app"
test -s "$app/Info.plist"
mkdir "$stage/Payload"
ditto --norsrc "$app" "$stage/Payload/Harbor.app"
(cd "$stage" && /usr/bin/zip -qry -9 "$ipa" Payload)
test -s "$ipa"
unzip -tq "$ipa"
unzip -q "$ipa" -d "$stage/check"
python3 scripts/ipados/verify.py "$stage/check/Payload/Harbor.app" IOS | tee "$root/verification.txt"
(cd "$root" && shasum -a 256 "${ipa##*/}" | tee "${ipa##*/}.sha256" && wc -c "${ipa##*/}")
