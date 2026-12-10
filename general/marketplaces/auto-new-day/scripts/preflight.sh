#!/usr/bin/env bash
# Checks the sweep needs before it starts. Prints one `FAIL: ...` or `WARN: ...`
# line per problem on stdout. Exit 1 if any FAIL, else 0.
# Usage: preflight.sh [--profile <file>] [--settings <file>]
set -uo pipefail

PROFILE="${AUTO_NEW_DAY_PROFILE:-$HOME/.config/auto-new-day/profile.json}"
SETTINGS="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
while [ $# -gt 0 ]; do
  case "$1" in
    --profile)
      PROFILE="$2"
      shift
      ;;
    --settings)
      SETTINGS="$2"
      shift
      ;;
    *)
      echo "FAIL: preflight: unknown arg $1"
      exit 1
      ;;
  esac
  shift
done

failed=0
fail() {
  echo "FAIL: $*"
  failed=1
}
warn() { echo "WARN: $*"; }

for bin in claude jq gh git tmux flock; do
  command -v "$bin" >/dev/null 2>&1 || fail "missing binary: $bin (PATH=$PATH)"
done

if [ ! -r "$PROFILE" ]; then
  fail "profile not readable: $PROFILE"
elif command -v jq >/dev/null 2>&1 && ! jq -e 'type == "object"' "$PROFILE" >/dev/null 2>&1; then
  fail "profile is not a JSON object: $PROFILE"
fi

if command -v gh >/dev/null 2>&1 && ! gh auth status >/dev/null 2>&1; then
  fail "gh is not authenticated (run: gh auth status)"
fi

# PreToolUse command hooks with no timeout can hang every Bash call of an unattended run.
if [ -r "$SETTINGS" ] && command -v jq >/dev/null 2>&1; then
  no_timeout=$(jq -r '[.hooks.PreToolUse[]?.hooks[]? | select(.type == "command" and (.timeout == null)) | .command | split(" ")[0]] | unique | join(", ")' "$SETTINGS" 2>/dev/null)
  [ -n "$no_timeout" ] && warn "PreToolUse hooks with no timeout in $SETTINGS: $no_timeout"
fi

exit "$failed"
