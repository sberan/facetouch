#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME='FaceTouch'
APP_BUNDLE="$APP_NAME.app"
mkdir -p .build
STAGING=$(mktemp -d "$PWD/.build/bundle.XXXXXX")
trap 'rm -rf "$STAGING"' EXIT
APP="$STAGING/$APP_BUNDLE"

BUILD_ARGS=(-c release --arch arm64 --arch x86_64)
swift build "${BUILD_ARGS[@]}"
BUILD_DIR=$(swift build "${BUILD_ARGS[@]}" --show-bin-path)
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/FocusLock"
cp "$BUILD_DIR/$APP_NAME" "$APP/Contents/MacOS/"
cp "$BUILD_DIR/FocusLockService" "$APP/Contents/Resources/focuslockd"
cp Sources/Info.plist "$APP/Contents/"
cp Sources/AppIcon.icns "$APP/Contents/Resources/"
cp scripts/install-focus-lock.sh "$APP/Contents/Resources/"
cp Resources/FocusLock/*.md "$APP/Contents/Resources/FocusLock/"
chmod 755 "$APP/Contents/Resources/install-focus-lock.sh"

DEVID='Developer ID Application: Sam Beran (3Z6WG8XPKY)'
SIGNING_ID='-'
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$DEVID"; then
    SIGNING_ID="$DEVID"
fi
codesign --force --sign "$SIGNING_ID" --options runtime "$APP/Contents/Resources/focuslockd"
codesign --force --sign "$SIGNING_ID" --entitlements Sources/FaceTouch.entitlements --options runtime "$APP"
codesign --verify --deep --strict "$APP"
for BINARY in "$APP/Contents/MacOS/FaceTouch" "$APP/Contents/Resources/focuslockd"; do
    ARCHITECTURES=" $(lipo "$BINARY" -archs) "
    [[ "$ARCHITECTURES" == *" arm64 "* && "$ARCHITECTURES" == *" x86_64 "* ]] || {
        echo "Missing a release architecture: $BINARY" >&2
        exit 1
    }
done

# Keep an app that is currently running backed by its original executable inode.
if [[ -e "$APP_BUNDLE" ]]; then mv "$APP_BUNDLE" "$STAGING/previous.app"; fi
mv "$APP" "$APP_BUNDLE"
printf 'Built %s\n' "$PWD/$APP_BUNDLE"
