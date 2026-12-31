#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
command -v gh >/dev/null || { echo "Install GitHub CLI and run gh auth login first."; exit 1; }
owner=$(gh api --hostname github.com user --jq .login)
target="$owner/Dewpoint"
url="https://github.com/$target.git"
if git remote get-url origin >/dev/null 2>&1 && [ "$(git remote get-url origin)" != "$url" ]; then
    echo "Existing origin differs from $url. Stopping."
    exit 1
fi
git rev-parse --verify refs/heads/main >/dev/null
parent() { gh api --hostname github.com "repos/$target" --jq '.parent.full_name'; }
if ! parent >/dev/null 2>&1; then
    gh api --hostname github.com -X POST repos/mattbirchler/Meaty/forks -f name=Dewpoint -F default_branch_only=true --silent
fi
for attempt in {1..12}; do
    if source=$(parent 2>/dev/null); then break; fi
    sleep 2
done
[ "${source:-}" = mattbirchler/Meaty ] || { echo "Cannot verify fork parent. Stopping."; exit 1; }
git remote get-url origin >/dev/null 2>&1 || git remote add origin "$url"
git -c credential.helper= -c 'credential.helper=!gh auth git-credential' push -u origin refs/heads/main:refs/heads/main
echo "https://github.com/$target"
