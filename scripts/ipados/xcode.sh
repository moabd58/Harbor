#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
# The standalone build and CI both supply these inputs before linking.
test -s dist-ipados/index.html
test -s src-tauri/ipados/native/Package.swift
cmp scripts/ipados/mpv.lock.json src-tauri/ipados/native/Licenses/mpv.lock.json
export BUNDLE_ID="${BUNDLE_ID:-app.harbor.ipados}"
TAURI_CONFIG=$(python3 -c 'import json, os; print(json.dumps({"identifier": os.environ["BUNDLE_ID"]}))')
export TAURI_CONFIG
config=${CONFIGURATION:-Release}
[[ "$config" == Release || "$config" == Debug ]] || exit 2
export IPHONEOS_DEPLOYMENT_TARGET=17.0
cd src-tauri/ipados
mkdir -p build
security find-certificate -a -p /System/Library/Keychains/SystemRootCertificates.keychain > build/roots.pem
grep -q "BEGIN CERTIFICATE" build/roots.pem
assets=Assets.xcassets
mkdir -p "$assets"/{AppIcon.appiconset,LaunchBackground.colorset,LaunchLogo.imageset}
cp ../icons/128x128.png "$assets/LaunchLogo.imageset/logo.png"
echo '{"images":[{"idiom":"universal","filename":"logo.png","scale":"2x"}],"info":{"author":"xcode","version":1}}' > "$assets/LaunchLogo.imageset/Contents.json"
echo '{"colors":[{"idiom":"universal","color":{"color-space":"srgb","components":{"red":"0.067","green":"0.071","blue":"0.078","alpha":"1.0"}}}],"info":{"author":"xcode","version":1}}' > "$assets/LaunchBackground.colorset/Contents.json"
sips -s format jpeg ../icons/ios/AppIcon-512@2x.png --out build/icon.jpg
sips -s format png build/icon.jpg --out "$assets/AppIcon.appiconset/icon.png"
echo '{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > "$assets/AppIcon.appiconset/Contents.json"
xcodegen generate
for sdk in "${@:-iphoneos}"; do
  case "$sdk" in
    iphoneos) arch=arm64; triple=aarch64-apple-ios; destination='generic/platform=iOS' ;;
    iphonesimulator)
      destination='generic/platform=iOS Simulator'
      arch=$(uname -m)
      case "$arch" in
        arm64) triple=aarch64-apple-ios-sim ;;
        x86_64) triple=x86_64-apple-ios ;;
        *) exit 2 ;;
      esac
      ;;
    *) exit 2 ;;
  esac
  out="$PWD/build/$sdk"
  mkdir -p "$out"
  cargo build --release --locked --target "$triple" --target-dir target
  cp "target/$triple/release/libharbor_ipados.a" "$out/"
  xcodebuild -project Harbor.xcodeproj -scheme Harbor -sdk "$sdk" -destination "$destination" \
    -configuration "$config" -derivedDataPath "$out/DerivedData" \
    ARCHS="$arch" CONFIGURATION_BUILD_DIR="$out/Products" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" PRODUCT_BUNDLE_IDENTIFIER="${BUNDLE_ID:-app.harbor.ipados}" \
    DEVELOPMENT_TEAM="${APPLE_TEAM:-}" CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" build
  test -x "$out/Products/Harbor.app/Harbor"
  python3 ../../scripts/ipados/clean_frameworks.py "$out/Products/Harbor.app" native/Package.swift
done
