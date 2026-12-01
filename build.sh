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
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/FocusLock" "$APP/Contents/Frameworks"
SPARKLE_FRAMEWORK=$(python3 - <<'PYTHON'
from pathlib import Path
frameworks = list(Path('.build/artifacts').rglob('Sparkle.framework'))
assert len(frameworks) == 1, f'Expected one Sparkle framework, found {len(frameworks)}'
print(frameworks[0])
PYTHON
)
ditto "$SPARKLE_FRAMEWORK" "$APP/Contents/Frameworks/Sparkle.framework"
cp "$BUILD_DIR/$APP_NAME" "$APP/Contents/MacOS/"
cp "$BUILD_DIR/FocusLockService" "$APP/Contents/Resources/focuslockd"
cp Sources/Info.plist "$APP/Contents/"
if [[ -n "${FACETOUCH_BUILD_NUMBER:-}" ]]; then
    [[ "$FACETOUCH_BUILD_NUMBER" =~ ^[0-9]+$ ]] || exit 1
    plutil -replace CFBundleVersion -string "$FACETOUCH_BUILD_NUMBER" "$APP/Contents/Info.plist"
fi
cp Sources/AppIcon.icns "$APP/Contents/Resources/"
cp scripts/install-focus-lock.sh "$APP/Contents/Resources/"
cp Resources/FocusLock/*.md "$APP/Contents/Resources/FocusLock/"
chmod 755 "$APP/Contents/Resources/install-focus-lock.sh"

DEVID='Developer ID Application: Sam Beran (3Z6WG8XPKY)'
SIGNING_ID='-'
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$DEVID"; then
    SIGNING_ID="$DEVID"
fi
SIGNING_ENTITLEMENTS="$STAGING/signing.entitlements"
cp Sources/FaceTouch.entitlements "$SIGNING_ENTITLEMENTS"
if [[ "$SIGNING_ID" == '-' ]]; then
    # Ad-hoc builds have no Team ID, so macOS cannot match the embedded framework
    # using Library Validation. Keep the other hardened-runtime protections.
    /usr/libexec/PlistBuddy -c 'Add :com.apple.security.cs.disable-library-validation bool true' "$SIGNING_ENTITLEMENTS"
fi
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
for COMPONENT in "$SPARKLE/Versions/B/XPCServices/Installer.xpc" "$SPARKLE/Versions/B/XPCServices/Downloader.xpc" "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" "$SPARKLE"; do
    codesign --force --sign "$SIGNING_ID" --options runtime --preserve-metadata=entitlements "$COMPONENT"
done
codesign --force --sign "$SIGNING_ID" --options runtime "$APP/Contents/Resources/focuslockd"
codesign --force --sign "$SIGNING_ID" --entitlements "$SIGNING_ENTITLEMENTS" --options runtime "$APP"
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
