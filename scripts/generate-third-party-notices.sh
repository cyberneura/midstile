#!/usr/bin/env bash
# Writes THIRD-PARTY-NOTICES.txt, and Sources/MidstileCore/Licenses.swift which
# carries it and LICENSE into the app (the menu's Third-Party Licenses window).
# Run it again after adding a dependency or
# changing LICENSE, and commit both files.
#
#   scripts/generate-third-party-notices.sh           # regenerate
#   scripts/generate-third-party-notices.sh --check   # exit 1 if either file is stale
#
# The test workflow runs --check in front of the build.
#
# Besides Apple's system frameworks (part of macOS, not distributed with
# Midstile), what ships is the Swift packages pinned in Package.resolved. Each
# is listed in KNOWN below with the license text of the pinned version, kept in
# vendor-licenses/<name>@<version>/: Sparkle comes in as a prebuilt framework,
# and --check runs before anything has been fetched. A dependency that is not in
# KNOWN, or a pin at another version than the one vendored, stops the script
# until its license has been looked at.
#
# Written for the bash 3.2 that ships with macOS.
set -euo pipefail

cd "$(dirname "$0")/.."

CHECK=false
case "${1:-}" in
  "") ;;
  --check) CHECK=true ;;
  *)
    echo "Usage: scripts/generate-third-party-notices.sh [--check]" >&2
    exit 1
    ;;
esac

NOTICES="THIRD-PARTY-NOTICES.txt"
SWIFT="Sources/MidstileCore/Licenses.swift"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/midstile-notices.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

# One line per package: identity|name|version|licenses|what ships|license text
KNOWN="sparkle|Sparkle|2.11.0|MIT; the bsdiff and SUSignatureVerifier code inside it BSD-2-Clause, sais-lite MIT, ed25519 Zlib|Sparkle.framework (with its Autoupdate and Updater.app helpers) in Contents/Frameworks|vendor-licenses/Sparkle@2.11.0/LICENSE"

# The manifest as SwiftPM reads it is the authority for what is declared:
# top-level dependencies (remote or local path) and binary targets of our own,
# which KNOWN never covers. Where swift is not installed the manifest cannot be
# evaluated, so a looser text search stands in (and says so); the test workflow
# always has swift.
known_pins=$(printf '%s\n' "$KNOWN" | cut -d'|' -f1,3 | tr '\n' ' ')
if command -v swift >/dev/null 2>&1; then
  if ! swift package dump-package > "$WORK/manifest.json"; then
    echo "Error: swift package dump-package failed." >&2
    exit 1
  fi
  if ! /usr/bin/env python3 - "$WORK/manifest.json" "$known_pins" <<'PY'
import json, sys
manifest = json.load(open(sys.argv[1]))
known = dict(pin.split("|") for pin in sys.argv[2].split())
problems = []
for dependency in manifest.get("dependencies", []):
    for kind, entries in dependency.items():
        for entry in entries:
            identity = entry.get("identity") if kind == "sourceControl" else None
            # Exactly the vendored version: a range, or another exact version
            # with a stale Package.resolved, could ship another version.
            if identity not in known or entry.get("requirement") != {"exact": [known[identity]]}:
                problems.append(kind + " " + json.dumps(entry))
problems += ["binary target " + t["name"] for t in manifest.get("targets", []) if t.get("type") == "binary"]
for item in problems:
    print(item, file=sys.stderr)
sys.exit(1 if problems else 0)
PY
  then
    echo "Error: the package declares dependencies this script has no license for (above)," >&2
    echo "or not pinned to exactly the version in KNOWN. Add them to KNOWN, with the license" >&2
    echo "text in vendor-licenses/." >&2
    exit 1
  fi
else
  echo "Note: swift not found; checking Package.swift by text search instead." >&2
  if grep -nE '\.binaryTarget[[:space:]]*(\(|$)' Package.swift >&2 ||
    grep -nE '\.package[[:space:]]*(\(|$)' Package.swift | grep -vF '"https://github.com/sparkle-project/Sparkle"' >&2; then
    echo "Error: Package.swift appears to declare a dependency this script has no license for (above)." >&2
    exit 1
  fi
fi

# The pins are what is built and shipped, including packages the dependencies
# pull in themselves.
if [ ! -f Package.resolved ]; then
  echo "Error: Package.resolved is missing. Run swift package resolve and commit it." >&2
  exit 1
fi
if ! pinned=$(/usr/bin/env python3 - Package.resolved <<'PY'
import json, sys
for pin in json.load(open(sys.argv[1]))["pins"]:
    print(pin["identity"] + "|" + pin.get("state", {}).get("version", "unversioned"))
PY
); then
  echo "Error: could not read Package.resolved." >&2
  exit 1
fi
pinned=$(printf '%s\n' "$pinned" | sort)
expected=$(printf '%s\n' "$KNOWN" | cut -d'|' -f1,3 | sort)
if [ "$pinned" != "$expected" ]; then
  echo "Error: the pins in Package.resolved are not the packages and versions in KNOWN." >&2
  echo "Pinned:" >&2
  echo "$pinned" >&2
  echo "Known:" >&2
  echo "$expected" >&2
  echo "Update KNOWN and vendor-licenses/ (license text from the pinned version's upstream)." >&2
  exit 1
fi

# Where the package has been fetched (any Mac that has built it), the vendored
# text has to be the fetched one.
while IFS='|' read -r identity name version licenses ships license; do
  if [ ! -f "$license" ]; then
    echo "Error: $license is missing." >&2
    exit 1
  fi
  for fetched in ".build/checkouts/$name/LICENSE" ".build/artifacts/$identity/$name/LICENSE"; do
    if [ -f "$fetched" ] && ! cmp -s "$fetched" "$license"; then
      echo "Error: $license differs from $fetched, the package as fetched." >&2
      exit 1
    fi
  done
done <<EOF
$KNOWN
EOF

{
  cat <<'NOTICES'
THIRD-PARTY NOTICES

Midstile bundles the open source libraries listed below. Each entry gives the
license, the packages it applies to, and the license text as shipped by the
package. Generated by scripts/generate-third-party-notices.sh; do not edit by hand.

Apart from these, Midstile links only Apple system frameworks (Foundation,
AppKit, CoreGraphics, ApplicationServices and Carbon), which are part of macOS
and are not distributed with Midstile.

################################################################################
# Swift packages
################################################################################
NOTICES
  while IFS='|' read -r identity name version licenses ships license; do
    printf '\n%s %s\n' "$name" "$version"
    printf 'License: %s\n' "$licenses"
    printf 'Ships as: %s\n\n' "$ships"
    cat "$license"
  done <<EOF
$KNOWN
EOF
} > "$WORK/notices"

# Both texts go into raw string literals (#"""..."""#), in which a backslash is
# ordinary text. The two sequences a raw literal still reacts to are refused
# rather than escaped, since neither has any business in a license.
for source in LICENSE "$WORK/notices"; do
  if grep -qF '"""#' "$source" || grep -qF '\#' "$source"; then
    echo "Error: $source contains a sequence that would end or interpolate a Swift raw string." >&2
    exit 1
  fi
done

# A multi-line literal drops the line break just before its closing delimiter,
# so the empty line after each text keeps the text's own final newline.
{
  cat <<'SWIFT'
// Generated by scripts/generate-third-party-notices.sh; do not edit by hand.
// MidstileCoreTests compares these with LICENSE and THIRD-PARTY-NOTICES.txt.

public enum Licenses {
    /// Midstile's own license: the LICENSE file at the root of the repository.
    public static let license = #"""
SWIFT
  cat LICENSE
  printf '\n"""#\n\n'
  printf '    /// The notices for everything Midstile bundles: THIRD-PARTY-NOTICES.txt.\n'
  printf '    public static let thirdPartyNotices = #"""\n'
  cat "$WORK/notices"
  printf '\n"""#\n}\n'
} > "$WORK/swift"

if $CHECK; then
  stale=0
  for pair in "$WORK/notices:$NOTICES" "$WORK/swift:$SWIFT"; do
    generated="${pair%%:*}"
    committed="${pair#*:}"
    if ! cmp -s "$generated" "$committed"; then
      echo "Error: $committed is out of date. Run scripts/generate-third-party-notices.sh and commit the result." >&2
      diff -u "$committed" "$generated" >&2 || true
      stale=1
    fi
  done
  exit "$stale"
fi

# Moved into place rather than written in place, so an interrupted run cannot
# leave half a file behind. The copy lands next to its target first because a
# mv across filesystems is a copy, not a rename.
cp "$WORK/notices" "$NOTICES.tmp"
mv "$NOTICES.tmp" "$NOTICES"
cp "$WORK/swift" "$SWIFT.tmp"
mv "$SWIFT.tmp" "$SWIFT"
echo "Wrote $NOTICES and $SWIFT"
