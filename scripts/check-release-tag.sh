#!/usr/bin/env bash
# Fails unless the tag TAG is absent or points at COMMIT.
#
# GitHub ignores a release's target_commitish when its tag already exists, so
# a tag pushed by hand to another commit would publish a dmg built from COMMIT
# next to that other commit's source. release.yml asks before creating the
# draft and again right before publishing (a re-run skips the earlier jobs).
#
# Required env: GH_TOKEN, GH_REPO (owner/repo), TAG (vX.Y.Z), COMMIT (sha)
set -euo pipefail

: "${GH_REPO:?GH_REPO is required}"
: "${TAG:?TAG is required}"
: "${COMMIT:?COMMIT is required}"

# Only 404 means "no such tag"; anything else unexpected stops the release
# rather than being guessed at.
status=$(gh api "repos/${GH_REPO}/git/ref/tags/${TAG}" --silent --include 2>/dev/null | head -n 1 | awk '{print $2}' || true)
case "$status" in
  404)
    echo "Tag ${TAG} does not exist yet."
    exit 0
    ;;
  200) ;;
  *)
    echo "::error::could not tell whether tag ${TAG} exists (HTTP ${status:-none}). Not guessing."
    exit 1
    ;;
esac

# The commit API peels an annotated tag down to its commit.
tag_commit=$(gh api "repos/${GH_REPO}/commits/refs/tags/${TAG}" --jq '.sha')
if [ "$tag_commit" != "$COMMIT" ]; then
  echo "::error::tag ${TAG} points at ${tag_commit}, not at ${COMMIT}. Delete or move the tag, then re-run."
  exit 1
fi
echo "Tag ${TAG} points at ${COMMIT}."
