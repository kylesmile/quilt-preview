#!/bin/bash
# Builds a release copy of Quilt Preview for Apple silicon Macs and packages it as a disk image
# ready to send: build/Quilt-Preview-<version>.dmg
#
# By default the app is signed ad hoc, which needs no Apple developer account. The person you
# send it to must approve it once (System Settings → Privacy & Security → Open Anyway).
#
# With an Apple Developer ID, set these to sign and notarize so it opens without that step:
#   DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE=<profile saved with `xcrun notarytool store-credentials`>
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
APP="build/Quilt Preview.app"
DMG="build/Quilt-Preview-$VERSION.dmg"

scripts/build_app.sh release

if [ -n "${DEVELOPER_ID:-}" ]; then
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID" "$APP"
else
  codesign --force --options runtime --sign - "$APP"
fi
codesign --verify --strict "$APP"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname "Quilt Preview" -srcfolder "$STAGE" -format UDZO "$DMG"

if [ -n "${DEVELOPER_ID:-}" ]; then
  codesign --force --sign "$DEVELOPER_ID" "$DMG"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
  fi
fi

echo "Packaged $DMG"
