#!/bin/zsh
# Build the universal AshesAndTechnology.saver with the macOS Command Line Tools.
set -euo pipefail
cd "${0:A:h}"
[[ "$(uname -s)" == Darwin ]] || { echo "macOS is required to build this screen saver." >&2; exit 1; }
MODE="${1:-build}"
BUILD_DIR=build
SWIFT_FLAGS=(-O)
case "$MODE" in
  build|install) ;;
  debug)
    BUILD_DIR=build/debug
    SWIFT_FLAGS=(-Onone -g -D DEBUG)
    ;;
  *) echo "Usage: ./build.sh [build|debug|install]" >&2; exit 2 ;;
esac

PROJECT=Cyberpunk.xcodeproj/project.xcproj
setting() { sed -nE "s/.*\"$1\": \"([^\"]*)\".*/\1/p" "$PROJECT" | head -1; }
VERSION=$(setting MARKETING_VERSION)
BUILD=$(setting CURRENT_PROJECT_VERSION)
BUNDLE_ID=$(setting PRODUCT_BUNDLE_IDENTIFIER)
MIN_OS=$(setting MACOSX_DEPLOYMENT_TARGET)
[[ -n "$VERSION" && -n "$BUILD" && -n "$BUNDLE_ID" && -n "$MIN_OS" ]] || { echo "Missing project build settings" >&2; exit 1; }

mkdir -p "$BUILD_DIR"
STAGE=$(mktemp -d "$PWD/$BUILD_DIR/stage.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT
OUT="$STAGE/AshesAndTechnology.saver/Contents"
mkdir -p "$OUT/MacOS" "$OUT/Resources"

for arch in arm64 x86_64; do
  xcrun swiftc "${SWIFT_FLAGS[@]}" -swift-version 5 -target "$arch-apple-macos$MIN_OS" -module-name AshesAndTechnology \
    -emit-library -Xlinker -bundle -o "$STAGE/AshesAndTechnology-$arch" Sources/**/*.swift \
    -framework ScreenSaver -framework Metal -framework MetalKit -framework MetalPerformanceShaders \
    -framework QuartzCore -framework AppKit -framework SwiftUI -framework CoreText -framework IOKit
done
xcrun lipo -create "$STAGE/AshesAndTechnology-arm64" "$STAGE/AshesAndTechnology-x86_64" -output "$OUT/MacOS/AshesAndTechnology"
cp Sources/Engine/Atmosphere.metal Sources/Resources/thumbnail.png Sources/Resources/thumbnail@2x.png LICENSE NOTICE.md "$OUT/Resources/"

cat > "$OUT/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleDisplayName</key><string>Cyberpunk</string>
  <key>CFBundleExecutable</key><string>AshesAndTechnology</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>Cyberpunk</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_OS</string>
  <key>NSPrincipalClass</key><string>AshesExperienceView</string>
  <key>NSHumanReadableCopyright</key><string>Based on Rain © 2026 Mariusz Ostrowski (MIT)</string>
</dict>
</plist>
PLIST
/usr/bin/plutil -lint "$OUT/Info.plist"
codesign --force --sign - "$STAGE/AshesAndTechnology.saver"
codesign --verify --strict "$STAGE/AshesAndTechnology.saver"
rm -rf "$BUILD_DIR/AshesAndTechnology.saver"
mv "$STAGE/AshesAndTechnology.saver" "$BUILD_DIR/"
echo "Built $BUILD_DIR/AshesAndTechnology.saver"

if [[ "$MODE" == install ]]; then
  DEST="$HOME/Library/Screen Savers"
  mkdir -p "$DEST"
  # Only replace our own product; leave the upstream Rain installation untouched.
  rm -rf "$DEST/AshesAndTechnology.saver"
  cp -R build/AshesAndTechnology.saver "$DEST/"
  echo "Installed to $DEST/AshesAndTechnology.saver"
  echo "Close System Settings. If the previous version remains cached, quit legacyScreenSaver in Activity Monitor."
fi
