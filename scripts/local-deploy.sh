#!/usr/bin/env bash
# Builds Midstile signed with Developer ID, notarizes it, and replaces and
# launches /Applications/Midstile.app.
#
#   scripts/local-deploy.sh
#
# MIDSTILE_SIGNING_IDENTITY and NOTARY_PROFILE (a notarytool Keychain profile)
# override the defaults.
set -euo pipefail

cd "$(dirname "$0")/.."

APP=/Applications/Midstile.app
NEW=/Applications/.Midstile.app.new
OLD=/Applications/.Midstile.app.old

MIDSTILE_SIGNING_IDENTITY="${MIDSTILE_SIGNING_IDENTITY:-Developer ID Application: Cyberneura K.K. (2YN5TLNQ9J)}" \
  scripts/make-app.sh
scripts/notarize.sh --keychain-profile "${NOTARY_PROFILE:-cyberneura-notary}" dist/Midstile.app
spctl --assess --type execute --verbose=2 dist/Midstile.app

rm -rf "$NEW"
ditto dist/Midstile.app "$NEW"

if [ -e "$OLD" ]; then
  echo "$OLD is left from a failed install: move it back to $APP or delete it, then run this again." >&2
  exit 1
fi

pkill -x midstile-app || true

# An interrupt between moving the old app aside and putting the new one in
# place would otherwise leave no app at $APP.
trap '[ -e "$APP" ] || [ ! -e "$OLD" ] || mv "$OLD" "$APP"; exit 130' INT TERM HUP

if [ -e "$APP" ]; then
  mv "$APP" "$OLD"
fi

if ! mv "$NEW" "$APP"; then
  [ ! -e "$OLD" ] || mv "$OLD" "$APP"
  exit 1
fi

trap - INT TERM HUP

if ! open "$APP"; then
  rm -rf "$APP"
  if [ -e "$OLD" ]; then
    mv "$OLD" "$APP"
    echo "The new build did not launch; the previous one is back in place." >&2
  else
    echo "The new build did not launch and has been removed." >&2
  fi
  exit 1
fi

rm -rf "$OLD"
echo "Installed $APP"
