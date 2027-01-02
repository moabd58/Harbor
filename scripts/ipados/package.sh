#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
root="$PWD/src-tauri/ipados/build"
app="$root/iphoneos/Products/Harbor.app"
name=Harbor-iPadOS-unsigned.ipa
if [[ ! -d "$app" || ! -s "$app/Info.plist" || ! -x "$app/Harbor" ]]; then
  echo "Missing or incomplete device app at $app" >&2
  echo "Run scripts/ipados/build.sh iphoneos on a Mac with Xcode before packaging." >&2
  exit 1
fi
stage=$(mktemp -d "$root/pack.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
ipa="$stage/$name"
mkdir "$stage/Payload"
ditto --norsrc "$app" "$stage/Payload/Harbor.app"
(cd "$stage" && /usr/bin/zip -qry -9 "$ipa" Payload)
test -s "$ipa"
unzip -tq "$ipa"
unzip -q "$ipa" -d "$stage/check"
python3 scripts/ipados/verify.py "$stage/check/Payload/Harbor.app" IOS | tee "$stage/verification.txt"
(cd "$stage" && shasum -a 256 "$name" | tee "$name.sha256" && wc -c "$name")
# Keep a failed candidate out of the upload path. Replace the IPA last.
mv -f "$stage/verification.txt" "$root/verification.txt"
mv -f "$ipa.sha256" "$root/$name.sha256"
mv -f "$ipa" "$root/$name"
