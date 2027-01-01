#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
app=src-tauri/ipados/build/iphonesimulator/Products/Harbor.app
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
for runtime in sorted(devices, reverse=True):
    if ".iOS-" not in runtime:
        continue
    for d in devices[runtime]:
        if d["name"].startswith("iPad") and d["isAvailable"]:
            print(d["udid"])
            sys.exit(0)
sys.exit("No available iPad simulator")
')
xcrun simctl bootstatus "$device" -b
# Only the simulator needs a local ad hoc signature to launch. The device
# package has already been verified and is outside this products directory.
codesign --force --sign - --timestamp=none "$app"
xcrun simctl install "$device" "$app"
container=$(xcrun simctl get_app_container "$device" "$bundle" data)
test -d "$container/tmp"
marker="$container/tmp/harbor-ready"
rm -f "$marker"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i color=c=blue:s=160x96:r=24:d=2 \
  -an -c:v mpeg4 -q:v 3 -pix_fmt yuv420p "$container/tmp/harbor-probe.mp4"
SIMCTL_CHILD_HARBOR_DECODE_PROBE=1 xcrun simctl launch --terminate-running-process "$device" "$bundle"
for ((i=0; i<75; i++)); do
  if test -s "$marker"; then
    cat "$marker"
    echo
    xcrun simctl terminate "$device" "$bundle"
    grep -q "^Ready\." "$marker"
    exit 0
  fi
  sleep 1
done
echo "Harbor did not report startup and mpv API readiness" >&2
exit 1
