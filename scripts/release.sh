#!/usr/bin/env bash
# Bumps VERSION on main, pushes it, and watches the Release workflow it starts.
#
#   scripts/release.sh [patch|minor|major]   (default: patch)
#
# The push starts the release (release.yml runs on every push to main and
# releases VERSION when it is unreleased), not this script: if this fails after
# pushing, the build still runs, and pushing the same version again does nothing.
# Requires an authenticated gh CLI.
set -euo pipefail

cd "$(dirname "$0")/.."

BUMP="${1:-patch}"
case "$BUMP" in
  patch | minor | major) ;;
  *)
    echo "Usage: scripts/release.sh [patch|minor|major]  (default: patch)" >&2
    exit 1
    ;;
esac

# Checked before anything is changed, so the script never stops halfway
# without knowing whether a release started.
if ! command -v gh >/dev/null 2>&1; then
  echo "Error: gh CLI not found. Install it and run 'gh auth login'." >&2
  exit 1
fi
if ! gh auth status >/dev/null 2>&1; then
  echo "Error: gh is not authenticated. Run 'gh auth login'." >&2
  exit 1
fi

# The release is built from origin/main, so only a clean main in step with it
# is bumped.
if [ "$(git branch --show-current)" != "main" ]; then
  echo "Error: not on the 'main' branch. Switch to main first." >&2
  exit 1
fi
if [ -n "$(git status --porcelain)" ]; then
  echo "Error: working tree is not clean. Commit or stash your changes first." >&2
  exit 1
fi
git fetch origin +main:refs/remotes/origin/main
if [ "$(git rev-parse HEAD)" != "$(git rev-parse origin/main)" ]; then
  echo "Error: local HEAD does not match origin/main. Push (or pull) first." >&2
  exit 1
fi

CURRENT=$(tr -d '[:space:]' < VERSION)
if ! [[ "$CURRENT" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  echo "Error: VERSION is not X.Y.Z: '$CURRENT'" >&2
  exit 1
fi
MAJOR=${BASH_REMATCH[1]}
MINOR=${BASH_REMATCH[2]}
PATCH=${BASH_REMATCH[3]}
case "$BUMP" in
  major) VERSION="$((MAJOR + 1)).0.0" ;;
  minor) VERSION="${MAJOR}.$((MINOR + 1)).0" ;;
  patch) VERSION="${MAJOR}.${MINOR}.$((PATCH + 1))" ;;
esac

# The repository pushed to, named on every gh call: gh's own default
# repository may be another remote.
REPO=$(gh repo view "$(git remote get-url origin)" --json nameWithOwner --jq '.nameWithOwner')

echo "Bumping version: ${CURRENT} -> ${VERSION} (${BUMP})"
echo "$VERSION" > VERSION
git add VERSION
git commit -m "Release v${VERSION}"
if ! git push origin HEAD:main; then
  echo "Error: push failed. The local release commit remains." >&2
  echo "  Undo it:  git reset --hard origin/main" >&2
  echo "  Or retry: git push origin HEAD:main" >&2
  exit 1
fi

echo "Waiting for the release run of v${VERSION} ..."
# The run of this very commit, not the latest run: another push may land
# meanwhile. Runs appear in the API after a delay; an API error counts as "not
# yet" instead of ending the loop under set -e.
RELEASE_SHA=$(git rev-parse HEAD)
RUN_ID=""
for _ in $(seq 1 60); do
  sleep 2
  RUN_ID=$(gh run list -R "$REPO" --workflow=release.yml --branch main --event push --limit 20 \
    --json databaseId,headSha \
    --jq "[.[] | select(.headSha == \"${RELEASE_SHA}\")] | .[0].databaseId // \"\"" \
    2>/dev/null || true)
  if [ -n "$RUN_ID" ]; then
    break
  fi
done
if [ -z "$RUN_ID" ]; then
  echo "Error: could not find the workflow run within 2 minutes." >&2
  echo "  The build may still be running: gh run list -R ${REPO} --workflow=release.yml" >&2
  exit 1
fi
echo "Watching run ${RUN_ID} ..."
gh run watch -R "$REPO" "$RUN_ID" --exit-status

# A successful run is not a published release: a run whose plan decided not
# to release (a newer version published first) also succeeds.
if [ "$(gh release view -R "$REPO" "v${VERSION}" --json isDraft --jq '.isDraft' 2>/dev/null || true)" != "false" ]; then
  echo "Error: the run succeeded but v${VERSION} is not published. See the plan job:" >&2
  echo "  gh run view -R ${REPO} ${RUN_ID} --log" >&2
  exit 1
fi

echo "Done: https://github.com/${REPO}/releases/tag/v${VERSION}"
