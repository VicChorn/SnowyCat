#!/bin/zsh
# Builds SnowyCat.app and packs it into build/SnowyCat-<version>.dmg
# (open → drag SnowyCat onto Applications).
set -euo pipefail
cd "$(dirname "$0")/.."

./scripts/build.sh
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
DMG="build/SnowyCat-$VERSION.dmg"

STAGE=$(mktemp -d)
cp -R build/SnowyCat.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname "SnowyCat" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG" >/dev/null
rm -rf "$STAGE"
echo "Created $DMG ($(du -h "$DMG" | cut -f1))"
