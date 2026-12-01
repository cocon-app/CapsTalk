#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="CapsTalk"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
ENTITLEMENTS="$ROOT_DIR/Resources/CapsTalk.entitlements"

echo "Building $APP_NAME (release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

# Prefer explicit SIGN_IDENTITY, else Developer ID Application hash, else Apple Development hash
IDENTITY="${SIGN_IDENTITY:-}"
IS_DEV_ID=false
if [ -z "$IDENTITY" ]; then
  DEV_ID_HASH="$(security find-identity -v -p codesigning | awk '/Developer ID Application:/{print $2; exit}')"
  if [ -n "$DEV_ID_HASH" ]; then
    IDENTITY="$DEV_ID_HASH"
    IS_DEV_ID=true
  fi
elif [[ "$IDENTITY" == Developer\ ID\ Application:* ]]; then
  IS_DEV_ID=true
fi

if [ -z "$IDENTITY" ]; then
  IDENTITY="$(security find-identity -v -p codesigning | awk '/Apple Development:/{print $2; exit}')"
fi

if [ "$IS_DEV_ID" = true ]; then
  echo "Signing $APP_BUNDLE with hardened runtime ($IDENTITY)..."
  codesign --force --deep --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$IDENTITY" "$APP_BUNDLE"
elif [ -n "$IDENTITY" ]; then
  echo "Signing $APP_BUNDLE with: $IDENTITY"
  codesign --force --deep --sign "$IDENTITY" "$APP_BUNDLE"
else
  echo "Signing $APP_BUNDLE (ad-hoc)..."
  codesign --force --deep --sign - "$APP_BUNDLE"
fi

echo "Done: $APP_BUNDLE"
