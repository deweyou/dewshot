#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_VARIANT="${FRAME_APP_VARIANT:-production}"
APP_SANDBOX="${FRAME_APP_SANDBOX:-0}"
PRINT_CONFIGURATION=false

case "$APP_SANDBOX" in
    0) DEFAULT_OUTPUT_ROOT="$ROOT_DIR/.build/app" ;;
    1) DEFAULT_OUTPUT_ROOT="$ROOT_DIR/.build/app-sandbox" ;;
    *)
        echo "Unsupported FRAME_APP_SANDBOX: $APP_SANDBOX (expected 0 or 1)" >&2
        exit 64
        ;;
esac
APP_OUTPUT_ROOT="${FRAME_APP_OUTPUT_ROOT:-$DEFAULT_OUTPUT_ROOT}"
SWIFT_BUILD_PATH="${FRAME_SWIFT_BUILD_PATH:-$ROOT_DIR/.build}"
SPARKLE_PACKAGE="$SWIFT_BUILD_PATH/artifacts/sparkle/Sparkle"
SPARKLE_PUBLIC_KEY="${FRAME_SPARKLE_PUBLIC_KEY:-}"
SPARKLE_FEED_URL="https://dewshot.deweyou.me/updates/appcast.xml"
WEBSITE_UPDATES=true
if [[ "$APP_SANDBOX" == 1 ]]; then
    WEBSITE_UPDATES=false
fi

case "${1:-}" in
    "")
        ;;
    --print-configuration)
        PRINT_CONFIGURATION=true
        ;;
    *)
        echo "Usage: $0 [--print-configuration]" >&2
        exit 64
        ;;
esac

if [[ $# -gt 1 ]]; then
    echo "Usage: $0 [--print-configuration]" >&2
    exit 64
fi

case "$APP_VARIANT" in
    production)
        APP_NAME="DewShot"
        BUNDLE_IDENTIFIER="dev.deweyou.dewshot"
        ;;
    development)
        APP_NAME="DewShot Dev"
        BUNDLE_IDENTIFIER="dev.deweyou.dewshot.dev"
        ;;
    *)
        echo "Unsupported FRAME_APP_VARIANT: $APP_VARIANT (expected production or development)" >&2
        exit 64
        ;;
esac

APP_DIR="$APP_OUTPUT_ROOT/$APP_NAME.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
CODESIGN_IDENTITY="${FRAME_CODESIGN_IDENTITY:--}"
VERSION_SOURCE="$ROOT_DIR/Sources/FrameCore/FrameVersion.swift"
APP_RESOURCES_DIR="$ROOT_DIR/Sources/FrameApp/Resources"

if [[ "$PRINT_CONFIGURATION" == true ]]; then
    cat <<CONFIGURATION
FRAME_APP_VARIANT=$APP_VARIANT
FRAME_APP_NAME=$APP_NAME
FRAME_BUNDLE_ID=$BUNDLE_IDENTIFIER
FRAME_APP_PATH=$APP_DIR
FRAME_WEBSITE_UPDATES=$WEBSITE_UPDATES
CONFIGURATION
    exit 0
fi

cd "$ROOT_DIR"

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

swift build --scratch-path "$SWIFT_BUILD_PATH" -c release
BUILD_DIR="$(swift build --scratch-path "$SWIFT_BUILD_PATH" -c release --show-bin-path)"
EXECUTABLE_PATH="$BUILD_DIR/DewShot"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_IDENTIFIER</string>
    <key>CFBundleExecutable</key>
    <string>DewShot</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>DewShot</string>
    <key>CFBundleShortVersionString</key>
    <string>$FRAME_SHORT_VERSION</string>
    <key>CFBundleVersion</key>
    <string>$FRAME_BUILD</string>
    <key>FrameWebsiteUpdatesEnabled</key>
    <$WEBSITE_UPDATES/>
    <key>UTExportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key>
            <string>dev.deweyou.frame.image-project</string>
            <key>UTTypeDescription</key>
            <string>DewShot Image Project</string>
            <key>UTTypeConformsTo</key>
            <array><string>public.data</string><string>public.content</string></array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array><string>frameimage</string></array>
            </dict>
        </dict>
    </array>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>FIREBASE_ANALYTICS_COLLECTION_ENABLED</key>
    <false/>
    <key>GOOGLE_ANALYTICS_DEFAULT_ALLOW_AD_PERSONALIZATION_SIGNALS</key>
    <false/>
    <key>GOOGLE_ANALYTICS_DEFAULT_ALLOW_AD_STORAGE</key>
    <false/>
    <key>GOOGLE_ANALYTICS_DEFAULT_ALLOW_AD_USER_DATA</key>
    <false/>
    <key>FirebaseAutomaticScreenReportingEnabled</key>
    <false/>
    <key>LSUIElement</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>DewShot needs screen access to take screenshots and record videos you request.</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

if [[ "$WEBSITE_UPDATES" == true && -n "$SPARKLE_PUBLIC_KEY" ]]; then
    if ! [[ "$SPARKLE_PUBLIC_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]]; then
        echo "FRAME_SPARKLE_PUBLIC_KEY must be a base64 Sparkle EdDSA public key." >&2
        exit 1
    fi
    app_info="$CONTENTS_DIR/Info.plist"
    plutil -insert SUFeedURL -string "$SPARKLE_FEED_URL" "$app_info"
    plutil -insert SUPublicEDKey -string "$SPARKLE_PUBLIC_KEY" "$app_info"
    plutil -insert CFBundleLocalizations -json '["en","zh-Hans"]' "$app_info"
    plutil -insert SURequireSignedFeed -bool true "$app_info"
    plutil -insert SUVerifyUpdateBeforeExtraction -bool true "$app_info"
    plutil -insert SUEnableAutomaticChecks -bool false "$app_info"
    plutil -insert SUAllowsAutomaticUpdates -bool false "$app_info"
    plutil -insert SUSendProfileInfo -bool false "$app_info"
fi

cp "$EXECUTABLE_PATH" "$MACOS_DIR/DewShot"
chmod +x "$MACOS_DIR/DewShot"

cp "$ROOT_DIR/assets/brand/dewshot-logo.svg" "$RESOURCES_DIR/dewshot-logo.svg"
cp "$ROOT_DIR/assets/brand/dewshot-wordmark.svg" "$RESOURCES_DIR/dewshot-wordmark.svg"
cp "$APP_RESOURCES_DIR/DewShot.icns" "$RESOURCES_DIR/DewShot.icns"
cp "$APP_RESOURCES_DIR/PrivacyInfo.xcprivacy" "$RESOURCES_DIR/PrivacyInfo.xcprivacy"
for bundle in "$BUILD_DIR"/*.bundle; do
    [[ -d "$bundle" ]] && cp -R "$bundle" "$RESOURCES_DIR/"
done
sentry_manifest="$BUILD_DIR/Sentry.framework/Resources/PrivacyInfo.xcprivacy"
mkdir -p "$RESOURCES_DIR/Sentry.bundle/Contents/Resources"
cp "$sentry_manifest" "$RESOURCES_DIR/Sentry.bundle/Contents/Resources/"
telemetry_root="${FRAME_TELEMETRY_ROOT:-$ROOT_DIR/.local/telemetry}"
telemetry_variant="$APP_VARIANT"
if [[ "$APP_VARIANT" == production && "$WEBSITE_UPDATES" == true && -n "$SPARKLE_PUBLIC_KEY" ]]; then
    telemetry_variant=website
    plutil -insert FrameWebsiteDistribution -bool true "$app_info"
fi
if [[ "$telemetry_variant" == website || -d "$telemetry_root" || "${FRAME_REQUIRE_TELEMETRY:-0}" == 1 ]]; then
    python3 "$ROOT_DIR/scripts/package-telemetry.py" "$telemetry_root" "$RESOURCES_DIR" "$telemetry_variant"
fi
mkdir -p "$RESOURCES_DIR/menubar"
cp "$APP_RESOURCES_DIR"/menubar/FrameStatusIcon*.png "$RESOURCES_DIR/menubar/"
cp "$APP_RESOURCES_DIR"/menubar/FrameStatusIconTemplate*.png "$RESOURCES_DIR/"

SIGNING_OPTIONS=(--force --sign "$CODESIGN_IDENTITY")
if [[ "${FRAME_HARDENED_RUNTIME:-0}" == 1 ]]; then
    SIGNING_OPTIONS+=(--options runtime --timestamp)
fi

SPARKLE_FRAMEWORK="$CONTENTS_DIR/Frameworks/Sparkle.framework"
mkdir -p "$CONTENTS_DIR/Frameworks"
ditto "$SPARKLE_PACKAGE/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$SPARKLE_FRAMEWORK"
cp "$SPARKLE_PACKAGE/LICENSE" "$RESOURCES_DIR/Sparkle-LICENSE.txt"

# Sign the nested executables before the framework and the outer app bundle.
SPARKLE_VERSION_DIR="$SPARKLE_FRAMEWORK/Versions/Current"
for component in "$SPARKLE_VERSION_DIR/Autoupdate" "$SPARKLE_VERSION_DIR/Updater.app" \
                 "$SPARKLE_VERSION_DIR"/XPCServices/*.xpc; do
    codesign "${SIGNING_OPTIONS[@]}" --preserve-metadata=entitlements "$component"
done
codesign "${SIGNING_OPTIONS[@]}" "$SPARKLE_FRAMEWORK"

if [[ "$APP_SANDBOX" == 1 ]]; then
    entitlements="$ROOT_DIR/scripts/app-sandbox.entitlements"
    if [[ "$APP_VARIANT" == development && "$CODESIGN_IDENTITY" != "-" && -d "$telemetry_root" ]]; then
        profile="${FRAME_DEV_PROFILE:-$telemetry_root/development.provisionprofile}"
        if [[ ! -f "$profile" ]]; then
            echo "A Mac development provisioning profile for $BUNDLE_IDENTIFIER is required for Firebase Keychain access. Set FRAME_DEV_PROFILE." >&2
            exit 1
        fi
        signing_temp="$(mktemp -d)"
        trap 'rm -rf "$signing_temp"' EXIT
        security cms -D -i "$profile" > "$signing_temp/profile.plist"
        team="$(plutil -extract TeamIdentifier.0 raw "$signing_temp/profile.plist")"
        app_id="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.application-identifier' "$signing_temp/profile.plist")"
        if [[ "$app_id" != "$team.$BUNDLE_IDENTIFIER" ]]; then
            echo "The development profile does not match $BUNDLE_IDENTIFIER." >&2
            exit 1
        fi
        cat "$profile" > "$CONTENTS_DIR/embedded.provisionprofile"
        cp "$entitlements" "$signing_temp/dev.entitlements"
        entitlements="$signing_temp/dev.entitlements"
        /usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string $app_id" "$entitlements"
        /usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string $team" "$entitlements"
    fi
    SIGNING_OPTIONS+=(--entitlements "$entitlements")
fi
codesign "${SIGNING_OPTIONS[@]}" "$APP_DIR"

echo "Packaged $APP_DIR"
echo "Variant: $APP_VARIANT ($BUNDLE_IDENTIFIER)"
if [[ "$CODESIGN_IDENTITY" == "-" ]]; then
    echo "Signed with ad-hoc identity"
else
    echo "Signed with identity: $CODESIGN_IDENTITY"
fi
