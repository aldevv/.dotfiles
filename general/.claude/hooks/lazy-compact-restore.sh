#!/usr/bin/env bash
# SessionStart hook (matcher: compact). Lists the lazy files this session read
# before the compaction, so read-only sessions get the reload prompt too
# (the Write/Edit reminder never fires for them).
set -euo pipefail

input=$(cat)

[[ "$input" =~ \"session_id\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]] || exit 0
read_list="$HOME/.cache/claude-lazy-reminder/${BASH_REMATCH[1]}.precompact/read.list"
[[ -s "$read_list" ]] || exit 0

echo "Lazy files read before this compaction (their content is no longer in context):"
sed 's/^/- /' "$read_list"
echo "Re-read the ones whose trigger still applies to the current work before acting on their rules."
