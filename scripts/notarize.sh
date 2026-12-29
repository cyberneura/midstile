#!/usr/bin/env bash
# Notarizes a signed Midstile.app or dmg and staples the ticket to it.
#
#   APPLE_ID=... APPLE_PASSWORD=... APPLE_TEAM_ID=... scripts/notarize.sh dist/Midstile.app
#   scripts/notarize.sh --keychain-profile cyberneura-notary dist/Midstile.app
#
# APPLE_PASSWORD is an app-specific password of APPLE_ID. An .app is sent as a
# zip (notarytool does not take a bundle), and the ticket is stapled to the
# .app itself, so the zip is thrown away.
set -euo pipefail

if [ "$#" -eq 3 ] && [ "$1" = "--keychain-profile" ] && [ -n "$2" ]; then
  NOTARY_AUTH=(--keychain-profile "$2")
  TARGET=$3
elif [ "$#" -eq 1 ]; then
  : "${APPLE_ID:?APPLE_ID is required}"
  : "${APPLE_PASSWORD:?APPLE_PASSWORD is required}"
  : "${APPLE_TEAM_ID:?APPLE_TEAM_ID is required}"
  NOTARY_AUTH=(--apple-id "$APPLE_ID" --password "$APPLE_PASSWORD" --team-id "$APPLE_TEAM_ID")
  TARGET=$1
else
  echo "Usage: scripts/notarize.sh [--keychain-profile PROFILE] <Midstile.app | file.dmg>" >&2
  exit 2
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/midstile-notarize.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

SUBMIT_OPTIONS=()
case "$TARGET" in
  *.app)
    [ -d "$TARGET/Contents" ] || { echo "Error: not an app bundle: $TARGET" >&2; exit 1; }
    SUBMIT="$WORK/$(basename "$TARGET" .app).zip"
    ditto -c -k --keepParent "$TARGET" "$SUBMIT"
    ;;
  *.dmg)
    [ -f "$TARGET" ] || { echo "Error: no such dmg: $TARGET" >&2; exit 1; }
    # notarytool's own check of the file type refused good, signed dmgs of
    # 0.15.0 three times in a row ("must be ... UDIF disk image"). The image is
    # verified here instead and that check skipped; Apple still examines the
    # upload, and anything but "Accepted" fails below.
    hdiutil verify "$TARGET" >&2
    SUBMIT="$TARGET"
    SUBMIT_OPTIONS=(--force)
    ;;
  *)
    echo "Error: expected an .app or a .dmg: $TARGET" >&2
    exit 2
    ;;
esac

# A non-zero submit must not end the script before the notarization log, which
# says why a submission was rejected, has been printed.
rc=0
result=$(xcrun notarytool submit "$SUBMIT" ${SUBMIT_OPTIONS[@]+"${SUBMIT_OPTIONS[@]}"} \
  "${NOTARY_AUTH[@]}" --wait --output-format json) || rc=$?
echo "$result"
status=$(echo "$result" | plutil -extract status raw -o - - 2>/dev/null || true)
if [ "$rc" -ne 0 ] || [ "$status" != "Accepted" ]; then
  id=$(echo "$result" | plutil -extract id raw -o - - 2>/dev/null || true)
  if [ -n "$id" ]; then
    xcrun notarytool log "$id" "${NOTARY_AUTH[@]}" || true
  fi
  echo "Error: notarization of $TARGET failed (exit $rc, status '${status:-none}')." >&2
  exit 1
fi

xcrun stapler staple "$TARGET"
xcrun stapler validate "$TARGET"
