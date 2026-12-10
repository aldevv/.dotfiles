#!/usr/bin/env bash
# PreCompact hook. Clears the per-session lazy-load tracking state so that the
# first Write/Edit after the compaction summary re-fires the reminder with the
# full unloaded set (every lazy file is effectively evicted from context).
# The old state is kept as <state>.precompact so lazy-compact-restore.sh can
# list what was loaded before the compaction.
set -euo pipefail

input=$(cat)

[[ "$input" =~ \"session_id\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]] || exit 0
state_dir="$HOME/.cache/claude-lazy-reminder/${BASH_REMATCH[1]}"
[[ -d "$state_dir" ]] || exit 0
rm -rf "$state_dir.precompact"
mv "$state_dir" "$state_dir.precompact"
