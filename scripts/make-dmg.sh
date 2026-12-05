#!/usr/bin/env bash
# Packs dist/Midstile.app (from scripts/make-app.sh) into dist/Midstile-<VERSION>.dmg,
# with a link to /Applications to drag it onto, and prints the dmg's path.
#
#   scripts/make-dmg.sh
#   MIDSTILE_SIGNING_IDENTITY="Developer ID Application: ..." scripts/make-dmg.sh
#
# With an identity the dmg is signed too; Gatekeeper checks the dmg itself when
# it is opened, separately from the app inside.
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION=$(tr -d '[:space:]' < VERSION)
APP="dist/Midstile.app"
DMG="dist/Midstile-${VERSION}.dmg"
# Created and signed here, moved to $DMG only when everything succeeded.
PARTIAL="dist/.Midstile-${VERSION}.partial.dmg"
# Removed before any check, so a failed run never leaves an earlier dmg of
# the same version looking like this build's.
rm -f "$DMG" "$PARTIAL"

[ -d "$APP/Contents" ] || { echo "Error: $APP not found; run scripts/make-app.sh first." >&2; exit 1; }
# The app must be the one built from this VERSION, not a leftover.
built=$(plutil -extract CFBundleShortVersionString raw -o - "$APP/Contents/Info.plist")
if [ "$built" != "$VERSION" ]; then
  echo "Error: $APP is version $built, VERSION is $VERSION." >&2
  exit 1
fi

STAGING=$(mktemp -d "${TMPDIR:-/tmp}/midstile-dmg.XXXXXX")
trap 'rm -rf "$STAGING" "$PARTIAL"' EXIT
ditto "$APP" "$STAGING/Midstile.app"
ln -s /Applications "$STAGING/Applications"

# hdiutil fails now and then with "Resource busy" on CI runners, where
# something still holds the freshly written files; a retry gets through.
created=false
for attempt in 1 2 3; do
  rm -f "$PARTIAL"
  if hdiutil create -volname "Midstile ${VERSION}" -srcfolder "$STAGING" \
    -format UDZO -fs HFS+ "$PARTIAL" >&2; then
    created=true
    break
  fi
  echo "hdiutil create failed (attempt $attempt); retrying ..." >&2
  sleep 5
done
if [ "$created" != true ]; then
  echo "Error: could not create $DMG." >&2
  exit 1
fi

IDENTITY="${MIDSTILE_SIGNING_IDENTITY:-}"
if [ -n "$IDENTITY" ] && [ "$IDENTITY" != "-" ]; then
  codesign --force --timestamp --sign "$IDENTITY" "$PARTIAL" >&2
  codesign --verify --strict --verbose=2 "$PARTIAL" >&2
fi
mv "$PARTIAL" "$DMG"

echo "$DMG"
