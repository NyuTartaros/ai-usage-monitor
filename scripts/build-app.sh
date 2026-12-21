#!/bin/bash
# Builds a universal AIUsageMonitor.app and a zip of it in dist/. Needs only the Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-$(cat VERSION)}"
APP="dist/AIUsageMonitor.app"

# Keep the build machine's folder names out of the binary.
FLAGS=(-c release --product AIUsageMonitor -Xswiftc -gnone
       -Xswiftc -file-prefix-map -Xswiftc "$PWD=." -Xlinker -S -Xlinker -x)
build() { swift build "${FLAGS[@]}" --triple "$1-apple-macosx14.0" --scratch-path ".build/$1"; }
build arm64 & A=$!
build x86_64 & B=$!
wait $A; wait $B

rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create .build/arm64/release/AIUsageMonitor .build/x86_64/release/AIUsageMonitor -output "$APP/Contents/MacOS/AIUsageMonitor"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
sed "s/__VERSION__/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"
xattr -cr "$APP"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"

if strings -a "$APP/Contents/MacOS/AIUsageMonitor" | grep -F -e "$HOME" -e "$(id -un)"; then
  echo "The binary contains a path or name from this machine" >&2; exit 1
fi
(cd dist && COPYFILE_DISABLE=1 zip -qrX AIUsageMonitor.zip AIUsageMonitor.app && shasum -a 256 AIUsageMonitor.zip > AIUsageMonitor.zip.sha256)
echo "Built dist/AIUsageMonitor.zip ($VERSION)"
