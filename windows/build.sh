#!/bin/bash
# Builds SnowyCat for Windows (works on macOS, Linux or Windows with the .NET SDK installed)
# and packs it as build/SnowyCat-Windows-<version>.zip next to the Mac DMG.
set -euo pipefail
cd "$(dirname "$0")"
DOTNET="${DOTNET:-$(command -v dotnet || echo "$HOME/.dotnet/dotnet")}"
VERSION=$(sed -n 's:.*<Version>\(.*\)</Version>.*:\1:p' SnowyCat.Windows.csproj)

rm -rf out
"$DOTNET" build SnowyCat.Windows.csproj -c Release -o out/SnowyCat -nologo -v quiet

STAGE=out/zip/SnowyCat
mkdir -p "$STAGE"
cp out/SnowyCat/SnowyCat.exe "$STAGE/"
[ -f out/SnowyCat/SnowyCat.exe.config ] && cp out/SnowyCat/SnowyCat.exe.config "$STAGE/"
cp "Read me.txt" "$STAGE/"

mkdir -p ../build
ZIP="../build/SnowyCat-Windows-$VERSION.zip"
rm -f "$ZIP"
(cd out/zip && zip -qr "../../$ZIP" SnowyCat)
echo "Built $ZIP"
