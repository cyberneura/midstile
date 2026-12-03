#!/usr/bin/env bash
# Builds dist/Midstile.app, unsigned, for local use.
#
# SwiftPM produces a bare executable, so the .app around it is assembled here:
# the universal binary and packaging/Info.plist with the version filled in from
# the VERSION file.
#
#   scripts/make-app.sh
#
# Release packaging (signing, notarization, dmg, Homebrew cask) is not set up
# yet. An unsigned build has a code signature that changes with every build, so
# macOS may ask for the Accessibility permission again after rebuilding: remove
# the old Midstile entry in System Settings > Privacy & Security > Accessibility
# and add the new build.
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION=$(tr -d '[:space:]' < VERSION)
if [ -z "$VERSION" ]; then
  echo "Error: VERSION is empty." >&2
  exit 1
fi

# Both architectures. The flags must be identical on both invocations:
# --show-bin-path answers for the flags it is given.
ARCHS=(--arch arm64 --arch x86_64)

echo "Building Midstile $VERSION (universal) ..."
swift build -c release "${ARCHS[@]}"
BIN_PATH=$(swift build -c release "${ARCHS[@]}" --show-bin-path)

APP="dist/Midstile.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_PATH/midstile-app" "$APP/Contents/MacOS/midstile-app"

archs=$(lipo -archs "$APP/Contents/MacOS/midstile-app")
case "$archs" in
  *arm64*x86_64*|*x86_64*arm64*) ;;
  *) echo "Error: midstile-app is not universal: $archs" >&2; exit 1 ;;
esac

# Matched together with the surrounding element so the comment in the plist,
# which names the placeholder, is left alone.
sed "s|<string>__VERSION__</string>|<string>${VERSION}</string>|g" \
  packaging/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null
if grep -q "<string>__VERSION__</string>" "$APP/Contents/Info.plist"; then
  echo "Error: the version placeholder is still in the Info.plist." >&2
  exit 1
fi

# Ad-hoc signature so the bundle is at least internally consistent; a real
# Developer ID signature is part of the release work still to do.
codesign --force --sign - "$APP"

echo "Built $APP"
