#!/usr/bin/env bash
set -e

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )"
cd "$DIR"

# 1. Ensure latest app is built
./Scripts/build_app.sh

# 2. Create staging directory for DMG
DMG_STAGING="build/dmg_staging"
rm -rf "$DMG_STAGING"
mkdir -p "$DMG_STAGING"

# Copy o.app
cp -R "build/o.app" "$DMG_STAGING/o.app"

# Create Applications symlink
ln -s /Applications "$DMG_STAGING/Applications"

# 3. Create compressed DMG
DMG_PATH="build/o.dmg"
rm -f "$DMG_PATH"
hdiutil create -volname "o" -srcfolder "$DMG_STAGING" -ov -format UDZO "$DMG_PATH"
rm -rf "$DMG_STAGING"

# 4. Create ZIP archive
cd build
rm -f o.zip
zip -r -y o.zip o.app
cd "$DIR"

echo "=== Packaging Complete ==="
echo "DMG: build/o.dmg"
echo "ZIP: build/o.zip"
