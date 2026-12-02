#!/bin/bash
# Commit every change, push it and land it on main through a rebase-merged pull request.
#
#   ./scripts/publish.sh -m "Commit message" [-b branch] [-f "PR footer line"]
#
# On main, a new branch is created first (-b, or auto/<date-time>). On another branch the work is
# committed there. The branch is rebased onto origin/main, pushed, given a pull request (reused if
# one is open), merged with --rebase, and deleted only once GitHub reports the PR as MERGED.
# Ends on an up-to-date main. Refuses to commit build products, DMGs, certificates or .env files.
source "$(dirname "$0")/environment.sh"
trap 'echo "ERROR: publish.sh failed at line $LINENO" >&2' ERR
repo=nguyenduchai/VieFinder
message="" branch="" footer=""
while getopts "m:b:f:" opt; do
  case "$opt" in
    m) message="$OPTARG" ;;
    b) branch="$OPTARG" ;;
    f) footer="$OPTARG" ;;
    *) echo "Usage: scripts/publish.sh -m message [-b branch] [-f footer]" >&2; exit 2 ;;
  esac
done
gh auth status >/dev/null 2>&1 || { echo "ERROR: gh is not signed in (gh auth login)" >&2; exit 1; }
git fetch --quiet origin main

current="$(git branch --show-current)"
[[ -n "$current" ]] || { echo "ERROR: detached HEAD; check out a branch first" >&2; exit 1; }
dirty="$(git status --porcelain)"
if [[ "$current" == main ]]; then
  [[ -n "$dirty" ]] || { echo "Nothing to publish."; exit 0; }
  branch="${branch:-auto/$(date +%Y%m%d-%H%M%S)}"
  git switch --quiet -c "$branch"
  current="$branch"
fi

if [[ -n "$dirty" ]]; then
  [[ -n "$message" ]] || { echo "ERROR: uncommitted changes need a commit message (-m)" >&2; exit 2; }
  git add -A
  forbidden="$(git diff --cached --name-only | grep -E '(^|/)(xcuserdata|DerivedData|build)/|\.(dmg|sha256|p12|p8|cer|mobileprovision|provisionprofile|xcresult)$|(^|/)\.env' || true)"
  if [[ -n "$forbidden" ]]; then
    git reset --quiet
    echo "ERROR: refusing to commit:" >&2; echo "$forbidden" >&2; exit 1
  fi
  git commit --quiet -m "$message"
fi

git rebase --quiet origin/main
ahead="$(git rev-list --count origin/main..HEAD)"
if [[ "$ahead" == 0 ]]; then
  echo "Branch $current has nothing that main lacks."
  git switch --quiet main && git pull --quiet --ff-only origin main
  exit 0
fi
git push --quiet --force-with-lease -u origin "$current"

pr="$(gh pr list --repo "$repo" --head "$current" --state open --json number --jq '.[0].number // empty')"
if [[ -z "$pr" ]]; then
  title="$(git log -1 --format=%s "$(git rev-list --reverse origin/main..HEAD | head -1)")"
  body="$(git log --reverse --format='- %s' origin/main..HEAD)"
  [[ -n "$footer" ]] && body+=$'\n\n'"$footer"
  url="$(gh pr create --repo "$repo" --base main --head "$current" --title "$title" --body "$body")"
  pr="${url##*/}"
fi
echo "Merging PR #$pr ($ahead commit(s)) into main…"
gh pr merge "$pr" --repo "$repo" --rebase
state="$(gh pr view "$pr" --repo "$repo" --json state --jq .state)"
[[ "$state" == MERGED ]] || { echo "ERROR: PR #$pr is $state, not MERGED; branch kept" >&2; exit 1; }

git switch --quiet main
git pull --quiet --ff-only origin main
git push --quiet origin --delete "$current" 2>/dev/null || true
git branch --quiet -D "$current"
echo "Published: main is at $(git log -1 --format='%h %s')"
