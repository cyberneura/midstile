#!/usr/bin/env bash
# Notarizes a signed Midstile.app or dmg and staples the ticket to it.
#
#   APPLE_ID=... APPLE_PASSWORD=... APPLE_TEAM_ID=... scripts/notarize.sh dist/Midstile.app
#
# APPLE_PASSWORD is an app-specific password of APPLE_ID. An .app is sent as a
# zip (notarytool does not take a bundle), and the ticket is stapled to the
# .app itself, so the zip is thrown away.
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "Usage: scripts/notarize.sh <Midstile.app | file.dmg>" >&2
  exit 2
fi
: "${APPLE_ID:?APPLE_ID is required}"
: "${APPLE_PASSWORD:?APPLE_PASSWORD is required}"
: "${APPLE_TEAM_ID:?APPLE_TEAM_ID is required}"

TARGET=$1
WORK=$(mktemp -d "${TMPDIR:-/tmp}/midstile-notarize.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

case "$TARGET" in
  *.app)
    [ -d "$TARGET/Contents" ] || { echo "Error: not an app bundle: $TARGET" >&2; exit 1; }
    SUBMIT="$WORK/$(basename "$TARGET" .app).zip"
    ditto -c -k --keepParent "$TARGET" "$SUBMIT"
    ;;
  *.dmg)
    [ -f "$TARGET" ] || { echo "Error: no such dmg: $TARGET" >&2; exit 1; }
    SUBMIT="$TARGET"
    ;;
  *)
    echo "Error: expected an .app or a .dmg: $TARGET" >&2
    exit 2
    ;;
esac

# A non-zero submit must not end the script before the notarization log, which
# says why a submission was rejected, has been printed.
rc=0
result=$(xcrun notarytool submit "$SUBMIT" \
  --apple-id "$APPLE_ID" --password "$APPLE_PASSWORD" --team-id "$APPLE_TEAM_ID" \
  --wait --output-format json) || rc=$?
echo "$result"
status=$(echo "$result" | plutil -extract status raw -o - - 2>/dev/null || true)
if [ "$rc" -ne 0 ] || [ "$status" != "Accepted" ]; then
  id=$(echo "$result" | plutil -extract id raw -o - - 2>/dev/null || true)
  if [ -n "$id" ]; then
    xcrun notarytool log "$id" \
      --apple-id "$APPLE_ID" --password "$APPLE_PASSWORD" --team-id "$APPLE_TEAM_ID" || true
  fi
  echo "Error: notarization of $TARGET failed (exit $rc, status '${status:-none}')." >&2
  exit 1
fi

xcrun stapler staple "$TARGET"
xcrun stapler validate "$TARGET"
