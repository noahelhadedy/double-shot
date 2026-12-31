#!/bin/sh
# Builds "Double Shot.app" (universal: Apple Silicon + Intel) and a zip for GitHub Releases.
# Usage: scripts/build-app.sh            ad-hoc signed
#        SIGN_IDENTITY="Developer ID Application: ..." scripts/build-app.sh
set -e
cd "$(dirname "$0")/.."

if ! xcode-select -p | grep -q "Xcode"; then
    echo "Double Shot needs full Xcode for the universal build. Run: sudo xcode-select -s /Applications/Xcode.app"
    exit 1
fi

VERSION=$(cat VERSION)
# Build number from the version (1.2.3 -> 10203), so it never depends on git history
BUILD=$(echo "$VERSION" | awk -F. '{ printf "%d%02d%02d", $1, $2, $3 }')
APP="dist/Double Shot.app"

# SwiftPM stamps the deployment target (14.0) as the SDK too, and macOS then gives the app its old
# look: no Liquid Glass, old switches. Stamp the SDK it's really built with. Still runs on macOS 14.
SDK=$(xcrun --show-sdk-version)
swift build -c release --arch arm64 --arch x86_64 -Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker "$SDK"
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/DoubleShot"
for arch in arm64 x86_64; do
    vtool -arch $arch -show-build "$BIN" | grep -q "sdk $SDK" || { echo "$arch is not stamped with SDK $SDK"; exit 1; }
done

rm -rf dist && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DoubleShot"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"

# App icon, an Icon Composer document: light, dark, clear and tinted on macOS 26+, and a plain
# .icns for older versions. The accent color goes in with it. Both come out of actool.
xcrun actool Resources/AppIcon.icon Resources/Colors.xcassets --accent-color AccentColor --compile "$APP/Contents/Resources" --app-icon AppIcon \
    --platform macosx --minimum-deployment-target 14.0 --output-partial-info-plist "$(mktemp)" \
    --output-format human-readable-text --errors --warnings
[ -f "$APP/Contents/Resources/AppIcon.icns" ] && [ -f "$APP/Contents/Resources/Assets.car" ] || { echo "The icon did not compile"; exit 1; }

# Menu bar cup (from KeepingYouAwake, MIT)
cp Resources/MenuBar/*.png "$APP/Contents/Resources/"
cp Resources/ThirdPartyLicenses.txt "$APP/Contents/Resources/"

# The two glasses in the panel, every level (scripts/icon/glasses.py)
cp Resources/Glasses/*.png "$APP/Contents/Resources/"

codesign --force --options runtime --timestamp=none --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"

# No extended attributes: as ._ files they break the signature for tools other than Archive Utility
(cd dist && ditto -c -k --keepParent --norsrc --noextattr "Double Shot.app" "DoubleShot-$VERSION.zip")
echo "Built $APP and dist/DoubleShot-$VERSION.zip"
