#!/usr/bin/env bash
# Print the URL of every open PR you authored whose title or branch names <key>,
# one per line, across every repo gh can see. Step 3 unions this with the ticket
# source's own links, which miss PRs opened since the last sweep or never linked.
#
# Usage: linked-prs.sh <item-key>   (e.g. ABC-123)
set -euo pipefail

key=${1:?usage: linked-prs.sh <item-key>}

gh search prs --author=@me --state=open --limit 50 "$key" \
  --json url,title --jq '.[].url' |
  while read -r url; do
    # The search also matches the body; keep only PRs that name the key in title or branch.
    gh pr view "$url" --json title,headRefName \
      --jq "select((.title + \" \" + .headRefName) | ascii_downcase | contains(\"${key,,}\")) | \"$url\""
  done
