#!/bin/bash
# Builds dist/StayActive.app (universal) and dist/StayActive-<version>.zip.
#   scripts/build.sh            build with an ad hoc signature
#   scripts/build.sh --version  print "<APP_VERSION> <BUILD_VERSION>"
# Set SIGNING_IDENTITY to sign with a real certificate instead of ad hoc.
set -euo pipefail

APP_VERSION="1.0.2"
BUILD_VERSION="3"

if [[ "${1:-}" == "--version" ]]; then
  echo "$APP_VERSION $BUILD_VERSION"
  exit 0
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
DIST="$ROOT/dist"
APP="$DIST/StayActive.app"
ZIP="$DIST/StayActive-$APP_VERSION.zip"

rm -rf "$BUILD/bin" "$APP" "$ZIP" "$ZIP.sha256"
mkdir -p "$BUILD/bin" "$APP/Contents/MacOS" "$APP/Contents/Resources"

for arch in arm64 x86_64; do
  echo "Compiling $arch..."
  swiftc -O -target "$arch-apple-macos13" "$ROOT"/Sources/StayActive/*.swift -o "$BUILD/bin/StayActive-$arch"
done
lipo -create "$BUILD"/bin/StayActive-* -output "$APP/Contents/MacOS/StayActive"

cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy \
  -c "Set :CFBundleShortVersionString $APP_VERSION" \
  -c "Set :CFBundleVersion $BUILD_VERSION" \
  "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/"

codesign --force --timestamp=none --sign "${SIGNING_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"

ditto -c -k --keepParent "$APP" "$ZIP"
(cd "$DIST" && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")

echo "Built $ZIP ($APP_VERSION, build $BUILD_VERSION)"
