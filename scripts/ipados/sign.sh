#!/bin/bash
# Run only on an ephemeral macOS Actions runner, with an explicit App ID profile.
set -euo pipefail
umask 077
: "${APPLE_CERT_P12_BASE64:?}" "${APPLE_CERT_PASSWORD:?}" "${APPLE_PROVISIONING_PROFILE_BASE64:?}"
root="$PWD"
tmp=$(mktemp -d "$RUNNER_TEMP/sign.XXXXXXXX")
keychain="$tmp/sign.keychain-db"
cleanup() {
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  rm -rf "$tmp"
}
trap cleanup EXIT
cd "$tmp"
unzip -q "$root/Harbor-iPadOS-unsigned.ipa"
app=Payload/Harbor.app
printf '%s' "$APPLE_CERT_P12_BASE64" | base64 -D > cert.p12
printf '%s' "$APPLE_PROVISIONING_PROFILE_BASE64" | base64 -D > "$app/embedded.mobileprovision"
security cms -D -i "$app/embedded.mobileprovision" > profile.plist
password=$(openssl rand -hex 32)
security create-keychain -p "$password" "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import cert.p12 -P "$APPLE_CERT_PASSWORD" -k "$keychain" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
security find-identity -v -p codesigning "$keychain" > identities
identity=$(python3 - <<'PY'
import datetime, hashlib, plistlib
from pathlib import Path
profile = plistlib.loads(Path("profile.plist").read_bytes())
bundle = plistlib.loads(Path("Payload/Harbor.app/Info.plist").read_bytes())["CFBundleIdentifier"]
identifier = profile["ApplicationIdentifierPrefix"][0] + "." + bundle
allowed = profile["Entitlements"]
if profile["ExpirationDate"] <= datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
    raise SystemExit("Expired provisioning profile")
if allowed["application-identifier"] != identifier:
    raise SystemExit("Provide an explicit provisioning profile for the app bundle ID")
keys = ("application-identifier", "com.apple.developer.team-identifier", "get-task-allow")
Path("entitlements.plist").write_bytes(plistlib.dumps({k: allowed[k] for k in keys if k in allowed}))
for cert in profile["DeveloperCertificates"]:
    fingerprint = hashlib.sha1(cert).hexdigest().upper()
    if fingerprint in Path("identities").read_text():
        print(fingerprint)
        break
else:
    raise SystemExit("Certificate does not match the profile or has expired")
PY
)
codesign --force --sign "$identity" --keychain "$keychain" --entitlements entitlements.plist \
  --generate-entitlement-der --timestamp=none "$app"
codesign --verify --strict "$app"
zip -qry -9 "$root/Harbor-iPadOS-signed.ipa" Payload
unzip -tq "$root/Harbor-iPadOS-signed.ipa"
