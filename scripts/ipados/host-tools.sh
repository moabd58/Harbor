#!/bin/bash
# GitHub's macOS 15 Intel and macOS 26 ARM64 images include Ninja, pkgconf
# and wget. Use the upstream universal tools to avoid Homebrew source builds.
set -euo pipefail
for tool in ninja pkg-config wget brew; do
  command -v "$tool"
done
tools=$(mktemp -d "${RUNNER_TEMP:?}/harbor-host.XXXXXXXX")
cd "$tools"
fetch() {
  local url=$1 sha=$2 name=$3
  curl --proto '=https' -fsSL --retry 3 "$url" -o "$name"
  echo "$sha  $name" | shasum -a 256 -c -
  unzip -q "$name"
}
fetch https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip \
  85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b xcodegen.zip
fetch https://github.com/KhronosGroup/glslang/releases/download/16.7.0/glslang-16.7.0-macos-universal-release.zip \
  3836a71b3061ae97774564322bf02076d09aa1442cfad8ca304e50c31380ecfd glslang.zip
python3 -m venv env
# FFmpeg here only generates the simulator fixture. The app links a different
# copy built from the pinned source with the iOS SDK.
cat >requirements.txt <<'WHEELS'
meson==1.13.1 --hash=sha256:a00d772ab99f1388b360f9641563927261b27856f61d0f34e3efee791967acf7
imageio-ffmpeg==0.6.0 --hash=sha256:9d2baaf867088508d4a3458e61eeb30e945c4ad8016025545f66c4b5aaef0a61 --hash=sha256:b1ae3173414b5fc5f538a726c4e48ea97edc0d2cdc11f103afee655c463fa742
WHEELS
env/bin/python -m pip install --require-hashes --only-binary=:all: --no-deps -r requirements.txt
fixture_tool=$(env/bin/python -c 'import imageio_ffmpeg; print(imageio_ffmpeg.get_ffmpeg_exe())')
ln -s "$fixture_tool" bin/ffmpeg
xcodegen/bin/xcodegen --version
bin/glslang --version
env/bin/meson --version
bin/ffmpeg -version
printf '%s\n' "$tools/xcodegen/bin" "$tools/bin" "$tools/env/bin" >> "${GITHUB_PATH:?}"
