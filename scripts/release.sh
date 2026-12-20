#!/usr/bin/env bash
#
# Tag a release and publish it on GitHub.
#
# Usage:
#   scripts/release.sh v0.1.0
#
# Release tags are permanent in this repo: once pushed, a tag cannot be moved
# or deleted. This script checks everything first and asks before tagging.

set -euo pipefail

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

TAG="${1:-}"
case "$TAG" in
  v[0-9]*.[0-9]*.[0-9]*) ;;
  *) die "usage: scripts/release.sh vMAJOR.MINOR.PATCH" ;;
esac
VERSION="${TAG#v}"

cd "$(dirname "$0")/.."

command -v gh >/dev/null 2>&1 || die "the GitHub CLI (gh) is not installed"

[ "$(git symbolic-ref --short HEAD)" = "main" ] || die "switch to main first"
[ -z "$(git status --porcelain)" ] || die "commit or stash your changes first"

git fetch -q origin main --tags
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] \
  || die "local main and origin/main differ: push or pull first"

git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && die "tag $TAG already exists"

grep -q "^## $VERSION\$" CHANGELOG.md || die "CHANGELOG.md has no '## $VERSION' section"

SHA="$(git rev-parse HEAD)"
RESULT="$(gh run list --commit "$SHA" --workflow validate.yml --limit 1 \
  --json conclusion --jq '.[0].conclusion // "none"')"
[ "$RESULT" = "success" ] \
  || die "the validate workflow has not passed for $SHA (result: ${RESULT:-none})"

printf 'Tag %s at %s? This cannot be undone. [y/N] ' "$TAG" "$(git rev-parse --short HEAD)"
read -r ANSWER
[ "$ANSWER" = "y" ] || [ "$ANSWER" = "Y" ] || die "cancelled"

# Use this version's section of the changelog as the release notes.
NOTES="$(awk -v v="## $VERSION" '
  $0 == v      { found = 1; next }
  found && /^## / { exit }
  found        { print }
' CHANGELOG.md)"

git tag -a "$TAG" -m "$TAG"
git push origin "$TAG"
printf '%s\n' "$NOTES" | gh release create "$TAG" --verify-tag --title "$TAG" --notes-file -

echo "Released $TAG"
