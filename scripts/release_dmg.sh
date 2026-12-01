#!/usr/bin/env bash
set -euo pipefail

# Build, sign with Developer ID Application, package DMG, and optionally notarize with Apple.
# Usage:
#   ./scripts/release_dmg.sh
#   NOTARY_PROFILE="CapsTalkNotary" ./scripts/release_dmg.sh

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="CapsTalk"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$ROOT_DIR/Resources/Info.plist")"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
DMG_STAGING="$DIST_DIR/dmg_staging"
DMG_VERSIONED="$DIST_DIR/${APP_NAME}-${VERSION}.dmg"
DMG_LATEST="$DIST_DIR/${APP_NAME}.dmg"

DEV_ID="$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application:/{print $2; exit}')"
if [ -z "$DEV_ID" ]; then
  echo "WARNING: 'Developer ID Application' certificate not found in Keychain."
  echo "To distribute publicly without Gatekeeper warnings:"
  echo "  Xcode -> Settings -> Accounts -> Manage Certificates -> '+' -> Developer ID Application"
  echo "Continuing with local signing..."
fi

"$ROOT_DIR/scripts/build_app.sh"

rm -rf "$DMG_STAGING" "$DMG_VERSIONED" "$DMG_LATEST"
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

echo "Creating $DMG_VERSIONED..."
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  "$DMG_VERSIONED"

rm -rf "$DMG_STAGING"

if [ -n "$DEV_ID" ]; then
  echo "Signing DMG with $DEV_ID..."
  codesign --force --timestamp --sign "$DEV_ID" "$DMG_VERSIONED"

  if [ -n "${NOTARY_PROFILE:-}" ]; then
    echo "Submitting to Apple Notarization (profile: $NOTARY_PROFILE)..."
    xcrun notarytool submit "$DMG_VERSIONED" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG_VERSIONED"
    xcrun stapler validate "$DMG_VERSIONED"
  else
    echo "Skipping notarization (set NOTARY_PROFILE=<keychain-profile> to enable)."
  fi
fi

cp "$DMG_VERSIONED" "$DMG_LATEST"

(
  cd "$DIST_DIR"
  shasum -a 256 "${APP_NAME}-${VERSION}.dmg" "${APP_NAME}.dmg" > SHA256SUMS.txt
)

echo "Release artifacts ready in $DIST_DIR:"
ls -lh "$DMG_VERSIONED" "$DMG_LATEST" "$DIST_DIR/SHA256SUMS.txt"
