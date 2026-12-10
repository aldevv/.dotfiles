#!/usr/bin/env bash
# Hook wrapper: run-if-cwd-under.sh <dir>[:<dir>...] -- <command> [args...]
# Runs the command (with the hook input on stdin) only when the session cwd is
# inside one of the dirs. Lets a hook that belongs to one tree sit in user settings
# without running in every other session.
set -euo pipefail

dirs=$1
shift
[[ "${1:-}" == "--" ]] && shift

input=$(cat)
cwd=$(jq -r '.cwd // ""' <<<"$input")
[[ -n "$cwd" ]] || cwd=$PWD
cwd=$(cd "$cwd" 2>/dev/null && pwd -P || printf '%s' "$cwd")

IFS=: read -ra roots <<<"$dirs"
for root in "${roots[@]}"; do
  root=$(cd "${root/#\~/$HOME}" 2>/dev/null && pwd -P) || continue
  if [[ "$cwd" == "$root" || "$cwd" == "$root"/* ]]; then
    exec "$@" <<<"$input"
  fi
done
exit 0
