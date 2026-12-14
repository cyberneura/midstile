#!/usr/bin/env bash
# Builds dist/Midstile.app.
#
# SwiftPM produces a bare executable, so the .app around it is assembled here:
# the universal binary and packaging/Info.plist with the version filled in from
# the VERSION file and the build time (SOURCE_DATE_EPOCH if set, else now).
#
#   scripts/make-app.sh
#   MIDSTILE_SIGNING_IDENTITY="Developer ID Application: ..." scripts/make-app.sh
#
# Without MIDSTILE_SIGNING_IDENTITY the bundle is signed ad hoc. An ad-hoc
# signature changes with every build, so macOS may ask for the Accessibility
# permission again after rebuilding: remove the old Midstile entry in System
# Settings > Privacy & Security > Accessibility and add the new build.
# With an identity it is signed with the hardened runtime and a secure
# timestamp, which notarization requires (.github/workflows/release.yml).
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION=$(tr -d '[:space:]' < VERSION)
if [ -z "$VERSION" ]; then
  echo "Error: VERSION is empty." >&2
  exit 1
fi

BUILT_AT="${SOURCE_DATE_EPOCH:-$(date +%s)}"
case "$BUILT_AT" in
  ''|*[!0-9]*|????????????*) echo "Error: the build time is not Unix seconds: $BUILT_AT" >&2; exit 1 ;;
esac

# Both architectures. The flags must be identical on both invocations:
# --show-bin-path answers for the flags it is given.
ARCHS=(--arch arm64 --arch x86_64)

# The finished bundle only appears once it is signed and verified: a failed
# run leaves no app behind that make-dmg.sh could mistake for this build.
FINAL="dist/Midstile.app"
APP="dist/.Midstile.app.partial"
rm -rf "$FINAL" "$APP"

echo "Building Midstile $VERSION (universal) ..."
swift build -c release "${ARCHS[@]}"
BIN_PATH=$(swift build -c release "${ARCHS[@]}" --show-bin-path)

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_PATH/midstile-app" "$APP/Contents/MacOS/midstile-app"
cp packaging/Resources/icon.icns packaging/Resources/Assets.car \
  Sources/MidstileApp/Resources/MenuBarIcon.png \
  Sources/MidstileApp/Resources/MenuBarIconAwake.png "$APP/Contents/Resources/"

archs=$(lipo -archs "$APP/Contents/MacOS/midstile-app")
case "$archs" in
  *arm64*x86_64*|*x86_64*arm64*) ;;
  *) echo "Error: midstile-app is not universal: $archs" >&2; exit 1 ;;
esac

# Matched together with the surrounding element so the comment in the plist,
# which names the placeholder, is left alone.
sed -e "s|<string>__VERSION__</string>|<string>${VERSION}</string>|g" \
  -e "s|<string>__BUILT_AT__</string>|<string>${BUILT_AT}</string>|g" \
  packaging/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null
if grep -qE "<string>__(VERSION|BUILT_AT)__</string>" "$APP/Contents/Info.plist"; then
  echo "Error: a placeholder is still in the Info.plist." >&2
  exit 1
fi

IDENTITY="${MIDSTILE_SIGNING_IDENTITY:--}"
if [ "$IDENTITY" = "-" ]; then
  codesign --force --sign - "$APP"
else
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict --verbose=2 "$APP"

mv "$APP" "$FINAL"
echo "Built $FINAL"
