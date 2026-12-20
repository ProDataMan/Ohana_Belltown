#!/usr/bin/env bash
# Show where work stands before you start. Read-only: it fetches from GitHub
# but never changes your files or branches. Usage: bash scripts/resume.sh
set -u
cd "$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "Run this inside the repository."; exit 1; }

git fetch --all --prune --quiet 2>/dev/null || echo "warning: fetch failed, showing local state only"

branch=$(git rev-parse --abbrev-ref HEAD)
echo "== Branch: $branch"
if upstream=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null); then
  read -r behind ahead < <(git rev-list --left-right --count "$upstream...HEAD")
  echo "   $behind behind and $ahead ahead of $upstream"
  [ "$behind" -gt 0 ] && echo "   -> run: git pull --ff-only"
  [ "$ahead" -gt 0 ] && echo "   -> unpushed commits: push before switching device"
else
  echo "   no upstream branch: push with git push -u origin $branch"
fi
dirty=$(git status --porcelain | wc -l | tr -d ' ')
[ "$dirty" -gt 0 ] && echo "   $dirty uncommitted change(s): commit or stash before switching device"

default=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || echo origin/main)
echo
echo "== STATE.md on $default"
git show "$default:STATE.md" 2>/dev/null || echo "(no STATE.md on $default)"

echo
echo "== Recently updated branches"
git for-each-ref --sort=-committerdate \
  --format='%(committerdate:short)  %(refname:short)  %(subject)' refs/remotes/origin \
  | awk '$2 != "origin" && $2 != "origin/HEAD"' | head -8

if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
  echo
  echo "== Open pull requests"
  gh pr list --limit 10
  echo
  echo "== Recent CI runs on $branch"
  gh run list --branch "$branch" --limit 5
else
  echo
  echo "(install and sign in to the GitHub CLI, gh, to see open PRs and CI here)"
fi
