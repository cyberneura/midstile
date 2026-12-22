#!/usr/bin/env bash
# Signs a release dmg for Sparkle and writes the appcast that Check for Updates
# reads (SUFeedURL: releases/latest/download/appcast.xml), then checks the
# appcast as written against the SUPublicEDKey of the app inside the dmg.
#
#   SPARKLE_ED_PRIVATE_KEY=... scripts/make-appcast.sh <dmg> <download url> <appcast.xml>
#
# SPARKLE_ED_PRIVATE_KEY is the private key as `generate_keys -x` exports it.
# It reaches sign_update on stdin only. The version, minimum macOS and public
# key are read from the app in the dmg, so the appcast cannot describe another
# build than the one it points to.
set -euo pipefail

cd "$(dirname "$0")/.."

if [ "$#" -ne 3 ]; then
  echo "Usage: SPARKLE_ED_PRIVATE_KEY=... scripts/make-appcast.sh <dmg> <download url> <appcast.xml>" >&2
  exit 2
fi
DMG=$1
URL=$2
OUT=$3

if [ -z "${SPARKLE_ED_PRIVATE_KEY:-}" ]; then
  echo "Error: SPARKLE_ED_PRIVATE_KEY is not set." >&2
  exit 1
fi
# Kept in a shell variable only, so that no child process inherits it.
PRIVATE_KEY=$SPARKLE_ED_PRIVATE_KEY
unset SPARKLE_ED_PRIVATE_KEY
[ -f "$DMG" ] || { echo "Error: no such dmg: $DMG" >&2; exit 1; }
case "$URL" in
  https://*) ;;
  *) echo "Error: the download URL must be https: $URL" >&2; exit 1 ;;
esac

# Comes with the Sparkle package, so it is there once the app has been built.
SIGN_UPDATE=.build/artifacts/sparkle/Sparkle/bin/sign_update
[ -x "$SIGN_UPDATE" ] || { echo "Error: $SIGN_UPDATE not found; run scripts/make-app.sh first." >&2; exit 1; }

WORK=$(mktemp -d "${TMPDIR:-/tmp}/midstile-appcast.XXXXXX")
MOUNT="$WORK/mount"
attached=false
cleanup() {
  if $attached; then
    hdiutil detach "$MOUNT" -quiet || hdiutil detach "$MOUNT" -force -quiet || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

mkdir "$MOUNT"
# Set first: an attach that fails halfway may still leave the volume mounted.
attached=true
hdiutil attach "$DMG" -readonly -nobrowse -noautoopen -mountpoint "$MOUNT" -quiet
PLIST="$MOUNT/Midstile.app/Contents/Info.plist"
[ -f "$PLIST" ] || { echo "Error: $DMG has no Midstile.app." >&2; exit 1; }
read_key() {
  plutil -extract "$1" raw -o - "$PLIST"
}
VERSION=$(read_key CFBundleVersion)
SHORT_VERSION=$(read_key CFBundleShortVersionString)
MINIMUM_SYSTEM=$(read_key LSMinimumSystemVersion)
PUBLIC_KEY=$(read_key SUPublicEDKey)
hdiutil detach "$MOUNT" -quiet
attached=false

for value in "$VERSION" "$SHORT_VERSION" "$MINIMUM_SYSTEM"; do
  if ! [[ "$value" =~ ^[0-9]+(\.[0-9]+)*$ ]]; then
    echo "Error: unexpected version value in the app's Info.plist: '$value'" >&2
    exit 1
  fi
done

# Assigned rather than substituted inline, so a failing sign_update stops here
# instead of leaving an empty signature in the appcast.
SIGNATURE=$(printf '%s' "$PRIVATE_KEY" | "$SIGN_UPDATE" --ed-key-file - -p "$DMG")
unset PRIVATE_KEY
if ! [[ "$SIGNATURE" =~ ^[A-Za-z0-9+/]{86}==$ ]]; then
  echo "Error: sign_update did not return a signature." >&2
  exit 1
fi
LENGTH=$(stat -f %z "$DMG")
PUB_DATE=$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')

# Every value is checked above or comes from sign_update / stat, and none can
# hold XML markup except the URL, whose ampersands are escaped.
XML_URL=${URL//&/&amp;}
cat > "$WORK/appcast.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Midstile</title>
    <link>https://github.com/cyberneura/midstile</link>
    <item>
      <title>Midstile ${SHORT_VERSION}</title>
      <pubDate>${PUB_DATE}</pubDate>
      <link>https://github.com/cyberneura/midstile/releases/tag/v${SHORT_VERSION}</link>
      <sparkle:version>${VERSION}</sparkle:version>
      <sparkle:shortVersionString>${SHORT_VERSION}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>${MINIMUM_SYSTEM}</sparkle:minimumSystemVersion>
      <enclosure url="${XML_URL}" length="${LENGTH}" type="application/octet-stream" sparkle:edSignature="${SIGNATURE}"/>
    </item>
  </channel>
</rss>
EOF

# Read back from the file that will be uploaded and checked as the app will
# check it: a key pair that does not match SUPublicEDKey would otherwise be
# published and leave every installed copy unable to update.
xpath() {
  xmllint --xpath "$1" "$WORK/appcast.xml"
}
written_signature=$(xpath 'string(//item/enclosure/@*[local-name()="edSignature"])')
written_length=$(xpath 'string(//item/enclosure/@length)')
written_url=$(xpath 'string(//item/enclosure/@url)')
written_version=$(xpath 'string(//item/*[local-name()="version"])')
if [ "$written_length" != "$LENGTH" ] || [ "$written_url" != "$URL" ] || [ "$written_version" != "$VERSION" ]; then
  echo "Error: the appcast does not read back as written." >&2
  exit 1
fi
swift scripts/verify-update-signature.swift "$PUBLIC_KEY" "$written_signature" "$DMG"

mkdir -p "$(dirname "$OUT")"
cp "$WORK/appcast.xml" "$OUT"
echo "Wrote $OUT for Midstile $SHORT_VERSION ($VERSION)."
