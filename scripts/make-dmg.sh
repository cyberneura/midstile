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

IDENTITY="${MIDSTILE_SIGNING_IDENTITY:-}"

# Creates, signs and verifies $PARTIAL in the given format. The image is
# verified again after signing, because codesign rewrites the end of the file,
# where the trailer that makes it a disk image lives. For 0.15.0 the signed dmg
# passed `codesign --verify` and was still refused by hdiutil as "corrupt
# image", every time.
build_dmg() {
  rm -f "$PARTIAL" || return 1
  hdiutil create -volname "Midstile ${VERSION}" -srcfolder "$STAGING" \
    -format "$1" -fs HFS+ "$PARTIAL" >&2 || return 1
  verify_image "created" || return 1
  if [ -n "$IDENTITY" ] && [ "$IDENTITY" != "-" ]; then
    codesign --force --timestamp --sign "$IDENTITY" "$PARTIAL" >&2 || return 1
    codesign --verify --strict --verbose=2 "$PARTIAL" >&2 || return 1
    verify_image "signed" || return 1
  fi
}

verify_image() {
  if hdiutil verify "$PARTIAL" >&2; then
    return 0
  fi
  # The trailer is the last 512 bytes, and its first four are "koly".
  echo "The $1 dmg is not a valid disk image ($(stat -f %z "$PARTIAL") bytes). The start of its last 512 bytes:" >&2
  tail -c 512 "$PARTIAL" | xxd | head -4 >&2
  return 1
}

# hdiutil also fails now and then with "Resource busy" on CI runners, where
# something still holds the freshly written files. UDZO is tried twice for
# that; the other formats lay the file out differently, in case the content of
# this version is what breaks it.
created=false
for format in UDZO UDZO ULFO UDBZ; do
  if build_dmg "$format"; then
    created=true
    break
  fi
  echo "Could not make a valid $format dmg; trying again ..." >&2
  sleep 5
done
if [ "$created" != true ]; then
  echo "Error: could not create $DMG." >&2
  exit 1
fi

mv "$PARTIAL" "$DMG"

echo "$DMG"
