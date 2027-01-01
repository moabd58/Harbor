#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
export IPHONEOS_DEPLOYMENT_TARGET=17.0
config=${CONFIGURATION:-Release}
[[ "$config" == Release || "$config" == Debug ]] || exit 2
pnpm run build:ipados
test -s dist-ipados/index.html
python3 scripts/ipados/mpv.py
cd src-tauri/ipados
mkdir -p build
security find-certificate -a -p /System/Library/Keychains/SystemRootCertificates.keychain > build/roots.pem
grep -q "BEGIN CERTIFICATE" build/roots.pem
assets=Assets.xcassets
mkdir -p "$assets"/{AppIcon.appiconset,LaunchBackground.colorset,LaunchLogo.imageset}
cp ../icons/128x128.png "$assets/LaunchLogo.imageset/logo.png"
echo '{"images":[{"idiom":"universal","filename":"logo.png","scale":"2x"}],"info":{"author":"xcode","version":1}}' > "$assets/LaunchLogo.imageset/Contents.json"
echo '{"colors":[{"idiom":"universal","color":{"color-space":"srgb","components":{"red":"0.067","green":"0.071","blue":"0.078","alpha":"1.0"}}}],"info":{"author":"xcode","version":1}}' > "$assets/LaunchBackground.colorset/Contents.json"
sips -s format jpeg ../icons/ios/AppIcon-512@2x.png --out "$assets/AppIcon.appiconset/icon.jpg"
echo '{"images":[{"filename":"icon.jpg","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > "$assets/AppIcon.appiconset/Contents.json"
xcodegen generate
for sdk in "${@:-iphoneos}"; do
  case "$sdk" in
    iphoneos) triple=aarch64-apple-ios; destination='generic/platform=iOS' ;;
    iphonesimulator) triple=aarch64-apple-ios-sim; destination='generic/platform=iOS Simulator' ;;
    *) exit 2 ;;
  esac
  out="$PWD/build/$sdk"
  mkdir -p "$out"
  cargo build --release --locked --target "$triple" --target-dir target
  cp "target/$triple/release/libharbor_ipados.a" "$out/"
  xcodebuild -project Harbor.xcodeproj -scheme Harbor -sdk "$sdk" -destination "$destination" \
    -configuration "$config" -derivedDataPath "$out/DerivedData" \
    CONFIGURATION_BUILD_DIR="$out/Products" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" PRODUCT_BUNDLE_IDENTIFIER="${BUNDLE_ID:-app.harbor.ipados}" \
    DEVELOPMENT_TEAM="${APPLE_TEAM:-}" CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" build
  test -x "$out/Products/Harbor.app/Harbor"
done
