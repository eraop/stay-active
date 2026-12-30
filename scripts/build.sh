#!/bin/bash
# Builds "dist/Stay Active.app" (universal) and dist/StayActive-<version>.zip.
#   scripts/build.sh            build and sign
#   scripts/build.sh --version  print "<APP_VERSION> <BUILD_VERSION>"
# Signs with the certificate from scripts/make_signing_cert.sh: SIGNING_P12 and
# SIGNING_PASSWORD, or by default ~/.stay-active-signing. Without one it signs ad hoc,
# and macOS then asks for Accessibility again after every update.
set -euo pipefail

APP_VERSION="1.0.6"
BUILD_VERSION="7"

if [[ "${1:-}" == "--version" ]]; then
  echo "$APP_VERSION $BUILD_VERSION"
  exit 0
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
DIST="$ROOT/dist"
APP="$DIST/Stay Active.app"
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

P12="${SIGNING_P12:-$HOME/.stay-active-signing/signing.p12}"
if [[ -f "$P12" ]]; then
  PASSWORD="${SIGNING_PASSWORD:-$(cat "$(dirname "$P12")/signing.password")}"
  # A throwaway keychain keeps the certificate out of the login keychain.
  KEYCHAIN="$BUILD/signing.keychain-db"
  KEYCHAIN_PASSWORD="$(openssl rand -hex 16)"
  # codesign finds the private key through the search list, so add the keychain there while signing.
  SEARCH_LIST=()
  while IFS= read -r k; do
    k="${k#"${k%%[![:space:]]*}"}"
    SEARCH_LIST+=("${k//\"/}")
  done < <(security list-keychains -d user)
  cleanup() {
    security list-keychains -d user -s "${SEARCH_LIST[@]}"
    security delete-keychain "$KEYCHAIN" 2> /dev/null || true
  }
  security delete-keychain "$KEYCHAIN" 2> /dev/null || true
  security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
  trap cleanup EXIT
  security list-keychains -d user -s "$KEYCHAIN" "${SEARCH_LIST[@]}"
  security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
  security import "$P12" -k "$KEYCHAIN" -P "$PASSWORD" -T /usr/bin/codesign > /dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" > /dev/null
  codesign --force --timestamp=none --keychain "$KEYCHAIN" --sign "StayActive Self-Signed" "$APP"
else
  echo "warning: no signing certificate at $P12; signing ad hoc" >&2
  codesign --force --timestamp=none --sign - "$APP"
fi
codesign --verify --strict "$APP"

ditto -c -k --keepParent "$APP" "$ZIP"
(cd "$DIST" && shasum -a 256 "$(basename "$ZIP")" > "$(basename "$ZIP").sha256")

echo "Built $ZIP ($APP_VERSION, build $BUILD_VERSION)"
