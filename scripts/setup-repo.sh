#!/usr/bin/env bash
#
# One-time setup for this repo on GitHub. Safe to run again: every step
# checks what is already there, so a second run only re-applies settings.
#
# Usage:
#   scripts/setup-repo.sh [repo-name]
#
# Options (environment variables):
#   VISIBILITY=public|private   default: public
#   REQUIRE_PR=1                require a pull request and a passing
#                               "validate" check before anything reaches main
#                               (default: 0, direct pushes to main allowed)
#
# Needs: git, and the GitHub CLI (gh) signed in with `gh auth login`.

set -euo pipefail

PLACEHOLDER_NAME="notify-contract"
REPO_NAME="${1:-$PLACEHOLDER_NAME}"
VISIBILITY="${VISIBILITY:-public}"
REQUIRE_PR="${REQUIRE_PR:-0}"
DESCRIPTION="Shared event and stats format that services use to report to the notify hub"

say()  { printf '\n==> %s\n' "$*"; }
warn() { printf '    (skipped) %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }

# --- checks -----------------------------------------------------------------

command -v git >/dev/null 2>&1 || die "git is not installed"
command -v gh  >/dev/null 2>&1 || die "the GitHub CLI (gh) is not installed: https://cli.github.com"
gh auth status >/dev/null 2>&1 || die "not signed in to GitHub: run 'gh auth login' first"

case "$VISIBILITY" in public|private) ;; *) die "VISIBILITY must be public or private" ;; esac
case "$REPO_NAME" in *[!A-Za-z0-9._-]*|"") die "repo name may only use letters, digits, '.', '_' and '-'" ;; esac

cd "$(dirname "$0")/.."
[ -f schema/event.v1.json ] || die "run this from inside the contract repo"

git config user.name  >/dev/null 2>&1 || die "git user.name is not set"
git config user.email >/dev/null 2>&1 || die "git user.email is not set"

OWNER="$(gh api user --jq .login)"
FULL="$OWNER/$REPO_NAME"

say "Setting up $FULL ($VISIBILITY)"

# --- fill in placeholders ---------------------------------------------------

if grep -q "OWNER/$PLACEHOLDER_NAME" README.md; then
  say "Filling in the owner and repo name in README.md"
  sed -e "s|OWNER/$PLACEHOLDER_NAME|$FULL|g" \
      -e "s|^# $PLACEHOLDER_NAME\$|# $REPO_NAME|" \
      -e "s|^$PLACEHOLDER_NAME = |$REPO_NAME = |" \
      -e "s|^$PLACEHOLDER_NAME @ |$REPO_NAME @ |" \
      README.md > README.md.tmp
  mv README.md.tmp README.md
fi

# --- local git repo ---------------------------------------------------------

if [ ! -d .git ]; then
  say "Creating the local git repo"
  git init -q
  git symbolic-ref HEAD refs/heads/main
fi

git add -A
if [ -n "$(git status --porcelain)" ]; then
  say "Committing"
  git commit -q -m "Add event and stats schemas with examples"
fi

BRANCH="$(git symbolic-ref --short HEAD)"
[ "$BRANCH" = "main" ] || die "expected to be on main, but on '$BRANCH'"

# --- GitHub repo ------------------------------------------------------------

if gh repo view "$FULL" >/dev/null 2>&1; then
  say "Repo already exists on GitHub, pushing"
  git remote get-url origin >/dev/null 2>&1 || git remote add origin "https://github.com/$FULL.git"
  git push -u origin main
else
  say "Creating the repo on GitHub and pushing"
  gh repo create "$FULL" "--$VISIBILITY" --description "$DESCRIPTION" \
    --source=. --remote=origin --push
fi

# --- general settings -------------------------------------------------------

say "Applying repo settings"
# Squash-only keeps main to one commit per change. Wiki and projects are off
# because this repo is schemas and docs only.
gh repo edit "$FULL" \
  --description "$DESCRIPTION" \
  --enable-issues \
  --enable-wiki=false \
  --enable-projects=false \
  --enable-squash-merge \
  --enable-merge-commit=false \
  --enable-rebase-merge=false \
  --delete-branch-on-merge \
  --allow-update-branch

# --- security ---------------------------------------------------------------

say "Turning on Dependabot alerts and security updates"
gh api -X PUT "repos/$FULL/vulnerability-alerts" --silent \
  || warn "could not enable Dependabot alerts"
gh api -X PUT "repos/$FULL/automated-security-fixes" --silent \
  || warn "could not enable Dependabot security updates"

say "Turning on secret scanning and push protection"
gh api -X PATCH "repos/$FULL" --silent --input - <<'JSON' \
  || warn "secret scanning is free on public repos only; skipped"
{
  "security_and_analysis": {
    "secret_scanning": { "status": "enabled" },
    "secret_scanning_push_protection": { "status": "enabled" }
  }
}
JSON

say "Turning on private vulnerability reporting"
gh api -X PUT "repos/$FULL/private-vulnerability-reporting" --silent \
  || warn "could not enable private vulnerability reporting"

say "Making the default workflow token read-only"
gh api -X PUT "repos/$FULL/actions/permissions/workflow" --silent \
  -f default_workflow_permissions=read \
  -F can_approve_pull_request_reviews=false \
  || warn "could not change workflow permissions"

# --- rulesets ---------------------------------------------------------------

# Creates the ruleset, or updates it if one with the same name exists.
# Reads the ruleset JSON from stdin.
apply_ruleset() {
  local name="$1" id body
  body="$(cat)"
  id="$(gh api "repos/$FULL/rulesets" --jq ".[] | select(.name == \"$name\") | .id" 2>/dev/null || true)"
  if [ -n "$id" ]; then
    printf '%s' "$body" | gh api -X PUT "repos/$FULL/rulesets/$id" --silent --input -
  else
    printf '%s' "$body" | gh api -X POST "repos/$FULL/rulesets" --silent --input -
  fi
}

say "Making release tags permanent"
# Every service pins a tag, so a tag must never move or disappear.
apply_ruleset "Release tags are permanent" <<'JSON' || warn "could not create the tag ruleset"
{
  "name": "Release tags are permanent",
  "target": "tag",
  "enforcement": "active",
  "conditions": { "ref_name": { "include": ["refs/tags/v*"], "exclude": [] } },
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    { "type": "update" }
  ]
}
JSON

if [ "$REQUIRE_PR" = "1" ]; then
  say "Protecting main: no force pushes, pull request and passing check required"
  apply_ruleset "Protect main" <<'JSON' || warn "could not create the branch ruleset"
{
  "name": "Protect main",
  "target": "branch",
  "enforcement": "active",
  "conditions": { "ref_name": { "include": ["~DEFAULT_BRANCH"], "exclude": [] } },
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" },
    {
      "type": "pull_request",
      "parameters": {
        "required_approving_review_count": 0,
        "dismiss_stale_reviews_on_push": false,
        "require_code_owner_review": false,
        "require_last_push_approval": false,
        "required_review_thread_resolution": false
      }
    },
    {
      "type": "required_status_checks",
      "parameters": {
        "strict_required_status_checks_policy": false,
        "required_status_checks": [ { "context": "validate" } ]
      }
    }
  ]
}
JSON
else
  say "Protecting main: no force pushes, no deletion"
  apply_ruleset "Protect main" <<'JSON' || warn "could not create the branch ruleset"
{
  "name": "Protect main",
  "target": "branch",
  "enforcement": "active",
  "conditions": { "ref_name": { "include": ["~DEFAULT_BRANCH"], "exclude": [] } },
  "rules": [
    { "type": "deletion" },
    { "type": "non_fast_forward" }
  ]
}
JSON
fi

# --- done -------------------------------------------------------------------

say "Done: https://github.com/$FULL"
cat <<EOF

Next:
  1. Check the first workflow run passed:   gh run list --repo $FULL --limit 1
  2. Review the schemas and examples, and push any changes.
  3. When you are happy, tag the release:   scripts/release.sh v0.1.0
     Tags cannot be moved or deleted afterwards.
EOF
