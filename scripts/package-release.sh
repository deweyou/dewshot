#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_SOURCE="${FRAME_VERSION_SOURCE:-$ROOT_DIR/Sources/FrameCore/FrameVersion.swift}"
OUTPUT_ROOT="${FRAME_RELEASE_OUTPUT_DIR:-$ROOT_DIR/.build/website-release}"
PACKAGE_APP_SCRIPT="${FRAME_PACKAGE_APP_SCRIPT:-$ROOT_DIR/scripts/package-app.sh}"
PACKAGE_SIGN_IDENTITY="${FRAME_RELEASE_CODESIGN_IDENTITY:-${FRAME_CODESIGN_IDENTITY:-}}"
NOTARY_PROFILE="${FRAME_NOTARY_PROFILE:-}"
SPARKLE_PUBLIC_KEY="${FRAME_SPARKLE_PUBLIC_KEY:-}"
SPARKLE_ACCOUNT="${FRAME_SPARKLE_ACCOUNT:-dewshot-website}"
SPARKLE_BIN="${FRAME_SWIFT_BUILD_PATH:-$ROOT_DIR/.build}/artifacts/sparkle/Sparkle/bin"

cd "$ROOT_DIR"

if [[ "$PACKAGE_SIGN_IDENTITY" != 'Developer ID Application: '* ]] ||
   ! security find-identity -v -p codesigning | grep -F "\"$PACKAGE_SIGN_IDENTITY\"" >/dev/null; then
    echo "Set FRAME_RELEASE_CODESIGN_IDENTITY to an installed Developer ID Application identity with its private key." >&2
    exit 1
fi
if [[ -z "$NOTARY_PROFILE" ]]; then
    echo "Set FRAME_NOTARY_PROFILE to the local notarytool keychain profile." >&2
    exit 1
fi
if [[ -z "$SPARKLE_PUBLIC_KEY" ]]; then
    echo "Set FRAME_SPARKLE_PUBLIC_KEY to the public key for the Sparkle signing account." >&2
    exit 1
fi

FRAME_SHORT_VERSION="$(
    sed -n 's/.*public static let shortVersion = "\(.*\)".*/\1/p' "$VERSION_SOURCE"
)"
FRAME_BUILD="$(
    sed -n 's/.*public static let build = "\(.*\)".*/\1/p' "$VERSION_SOURCE"
)"

if [[ -z "$FRAME_SHORT_VERSION" || -z "$FRAME_BUILD" ]]; then
    echo "Unable to read DewShot version constants from $VERSION_SOURCE" >&2
    exit 1
fi

ARTIFACT_NAME="DewShot-$FRAME_SHORT_VERSION-build.$FRAME_BUILD"
RELEASE_DIR="$OUTPUT_ROOT/$ARTIFACT_NAME"
if [[ -e "$RELEASE_DIR" ]]; then
    echo "Release already exists: $RELEASE_DIR. Use another output directory to rebuild it." >&2
    exit 1
fi
mkdir -p "$OUTPUT_ROOT"
WORK_DIR="$(mktemp -d "$OUTPUT_ROOT/.${ARTIFACT_NAME}.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT
DMG_STAGE_DIR="$WORK_DIR/dmg-stage"
APP_DIR="$DMG_STAGE_DIR/DewShot.app"
mkdir -p "$DMG_STAGE_DIR" "$WORK_DIR/artifacts"
ZIP_PATH="$WORK_DIR/artifacts/$ARTIFACT_NAME.zip"
DMG_PATH="$WORK_DIR/artifacts/$ARTIFACT_NAME.dmg"

FRAME_APP_VARIANT=production FRAME_APP_SANDBOX=0 FRAME_HARDENED_RUNTIME=1 \
    FRAME_APP_OUTPUT_ROOT="$DMG_STAGE_DIR" FRAME_CODESIGN_IDENTITY="$PACKAGE_SIGN_IDENTITY" \
    FRAME_REQUIRE_TELEMETRY=1 FRAME_SPARKLE_PUBLIC_KEY="$SPARKLE_PUBLIC_KEY" \
    "$PACKAGE_APP_SCRIPT"
codesign --verify --deep --strict "$APP_DIR"
if [[ "$(plutil -extract FrameWebsiteDistribution raw "$APP_DIR/Contents/Info.plist")" != true ||
      ! -s "$APP_DIR/Contents/Resources/GoogleService-production.plist" ||
      ! -s "$APP_DIR/Contents/Resources/sentry-production.txt" ]]; then
    echo "Missing website telemetry configuration in signed app." >&2
    exit 1
fi
if [[ "$("$SPARKLE_BIN/generate_keys" --account "$SPARKLE_ACCOUNT" -p)" != "$SPARKLE_PUBLIC_KEY" ]]; then
    echo "The Sparkle Keychain public key does not match the key embedded in the app." >&2
    exit 1
fi
if [[ " $(lipo -archs "$APP_DIR/Contents/MacOS/DewShot") " != *' arm64 '* ]]; then
    echo "The website download must support Apple silicon (arm64)." >&2
    exit 1
fi

notarize() {
    local artifact="$1" receipt="$2" status
    xcrun notarytool submit "$artifact" --keychain-profile "$NOTARY_PROFILE" \
        --wait --output-format json > "$WORK_DIR/$receipt"
    cat "$WORK_DIR/$receipt"
    status="$(plutil -extract status raw "$WORK_DIR/$receipt")"
    if [[ "$status" != Accepted ]]; then
        echo "Notarization status: $status. Use notarytool log with the submission ID above." >&2
        return 1
    fi
    cp "$WORK_DIR/$receipt" "$WORK_DIR/artifacts/$receipt"
}

ditto -c -k --keepParent "$APP_DIR" "$WORK_DIR/app.zip"
notarize "$WORK_DIR/app.zip" notarization-app.json
xcrun stapler staple "$APP_DIR"
xcrun stapler validate "$APP_DIR"
spctl --assess --type execute --verbose "$APP_DIR"
ditto -c -k --keepParent "$APP_DIR" "$ZIP_PATH"

ln -s /Applications "$DMG_STAGE_DIR/Applications"
hdiutil create \
    -volname "DewShot $FRAME_SHORT_VERSION" \
    -srcfolder "$DMG_STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"
codesign --sign "$PACKAGE_SIGN_IDENTITY" --timestamp "$DMG_PATH"
notarize "$DMG_PATH" notarization-dmg.json
xcrun stapler staple "$DMG_PATH"
xcrun stapler validate "$DMG_PATH"
spctl --assess --type open --context context:primary-signature --verbose "$DMG_PATH"

APPCAST_DIR="$WORK_DIR/appcast"
mkdir -p "$APPCAST_DIR"
cp "$ZIP_PATH" "$APPCAST_DIR/"
"$SPARKLE_BIN/generate_appcast" --account "$SPARKLE_ACCOUNT" --maximum-deltas 0 \
    --download-url-prefix "https://github.com/deweyou/dewshot/releases/download/v$FRAME_SHORT_VERSION/" \
    "$APPCAST_DIR"
python3 "$ROOT_DIR/scripts/embed-release-notes.py" "$APPCAST_DIR/appcast.xml" \
    "$FRAME_SHORT_VERSION" "$FRAME_BUILD"
"$SPARKLE_BIN/sign_update" --account "$SPARKLE_ACCOUNT" "$APPCAST_DIR/appcast.xml"
"$SPARKLE_BIN/sign_update" --account "$SPARKLE_ACCOUNT" --verify "$APPCAST_DIR/appcast.xml"
cp "$APPCAST_DIR/appcast.xml" "$WORK_DIR/artifacts/"

(
    cd "$WORK_DIR/artifacts"
    shasum -a 256 "$(basename "$ZIP_PATH")" "$(basename "$DMG_PATH")" > SHA256SUMS
)

mv "$WORK_DIR/artifacts" "$RELEASE_DIR"

cat <<SUMMARY
Release artifacts created:
  $RELEASE_DIR/$(basename "$ZIP_PATH")
  $RELEASE_DIR/$(basename "$DMG_PATH")
  $RELEASE_DIR/appcast.xml
  $RELEASE_DIR/SHA256SUMS
SUMMARY
