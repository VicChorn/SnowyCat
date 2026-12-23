#!/bin/zsh
# Renders the README animations into docs/media/ from the app's own pixel art
# (no screen recording involved). Needs only the Xcode Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."
S=Sources/SnowyCat
TMP=$(mktemp -d)
swiftc -O $S/PixelGrid.swift $S/PetSpecies.swift $S/Corgi.swift $S/Bear.swift $S/FireplaceArt.swift $S/TreeArt.swift $S/LightsArt.swift \
  scripts/media/Desktop.swift scripts/media/Play.swift scripts/media/Lights.swift scripts/media/main.swift -o "$TMP/make_media"
"$TMP/make_media" docs/media "$@"
rm -rf "$TMP"
# App icon for the README header
sips -s format png -z 256 256 Resources/AppIcon.icns --out docs/media/icon.png >/dev/null
echo "Done: docs/media"
