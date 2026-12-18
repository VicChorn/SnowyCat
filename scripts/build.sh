#!/bin/zsh
# Builds SnowyCat.app into ./build (universal: Apple Silicon + Intel).
set -euo pipefail
cd "$(dirname "$0")/.."

# Build each architecture separately (works with Command Line Tools, no Xcode needed).
BINS=()
for ARCH in arm64 x86_64; do
  swift build -c release --triple "$ARCH-apple-macosx13.0"
  BINS+=("$(swift build -c release --triple "$ARCH-apple-macosx13.0" --show-bin-path)/SnowyCat")
done
mkdir -p build
lipo -create "${BINS[@]}" -output build/SnowyCat-universal
BIN=build/SnowyCat-universal

APP=build/SnowyCat.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SnowyCat"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"

# Ad-hoc signature: fine for running locally, no Apple Developer account needed.
codesign --force --deep --sign - --requirements "=designated => identifier \"local.snowycat.app\"" "$APP"
echo "Built $APP"
