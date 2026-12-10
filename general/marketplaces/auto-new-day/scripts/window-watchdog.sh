#!/usr/bin/env bash
# Watch one dispatched claude pane for stalls and record them in
# <item-prefix>.blocked.md so the day's outcomes view shows them.
#
# Usage:
#   window-watchdog.sh <pane> <item-prefix>
#
#   pane         tmux pane target, preferably a pane id (%12).
#   item-prefix  path without suffix, e.g. <date-dir>/dispatch/review-foo-21.
#                Writes <item-prefix>.blocked.md; stops early once
#                <item-prefix>.done.json exists.
#
# Checks at WATCHDOG_CHECKS seconds after start (default "30 120 600"):
#   - a dialog or question still on screen (trust, selection prompt)
#   - pane gone or dead
#   - no claude process in the pane
#   - pane text unchanged since the previous check (stalled), from the
#     second check on
# The first hit writes blocked.md (reason + last 20 pane lines) and exits.
# Never types into the pane and never kills anything.

set -uo pipefail

PANE=${1:-}
PREFIX=${2:-}
if [ -z "$PANE" ] || [ -z "$PREFIX" ]; then
  sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
fi

read -r -a CHECKS <<<"${WATCHDOG_CHECKS:-30 120 600}"
DIALOG_RE='Yes, I trust this folder|[Ee]nter to confirm|esc to cancel'
BLOCKED="$PREFIX.blocked.md"
DONE="$PREFIX.done.json"

# $1=pane pid; true when it or any descendant is a claude process.
has_claude_process() {
  local root=$1
  ps -e -o pid=,ppid=,comm= | awk -v root="$root" '
    { parent[$1] = $2; name = $3; sub(/.*\//, "", name); comm[$1] = name }
    END {
      for (p in comm) {
        if (comm[p] != "claude" && comm[p] !~ /^[0-9]+\.[0-9]+\.[0-9]+$/) continue
        for (q = p; q != "" && q != 0 && q != 1; q = parent[q]) if (q == root) exit 0
      }
      exit 1
    }'
}

# $1=reason, $2=check offset in seconds, $3=pane text.
write_blocked() {
  local reason=$1 at=$2 screen=$3
  mkdir -p "$(dirname "$BLOCKED")"
  {
    echo "# watchdog blocked"
    echo
    echo "when:   $(date -Iseconds)"
    echo "reason: $reason"
    echo "check:  ${at}s after launch"
    echo "pane:   $PANE"
    echo
    echo '```'
    printf '%s\n' "$screen" | grep -v '^[[:space:]]*$' | tail -n 20
    echo '```'
  } >>"$BLOCKED"
}

start=$SECONDS
prev_hash=""
for at in "${CHECKS[@]}"; do
  wait_s=$((start + at - SECONDS))
  [ "$wait_s" -gt 0 ] && sleep "$wait_s"
  [ -e "$DONE" ] && exit 0

  # tmux 3.7 exits 0 with empty output for a missing target, so test the pane id.
  read -r id dead pid <<<"$(tmux display-message -p -t "$PANE" '#{pane_id} #{pane_dead} #{pane_pid}' 2>/dev/null)"
  if [ -z "${id:-}" ]; then
    write_blocked "pane gone before the item finished" "$at" ""
    exit 0
  fi
  screen=$(tmux capture-pane -p -t "$PANE" 2>/dev/null || true)

  if [ "$dead" = "1" ]; then
    write_blocked "pane dead before the item finished" "$at" "$screen"
    exit 0
  fi
  if grep -qE "$DIALOG_RE" <<<"$screen"; then
    write_blocked "dialog or question waiting on screen" "$at" "$screen"
    exit 0
  fi
  if ! has_claude_process "$pid"; then
    write_blocked "no claude process running in the pane" "$at" "$screen"
    exit 0
  fi
  hash=$(printf '%s' "$screen" | cksum)
  if [ -n "$prev_hash" ] && [ "$hash" = "$prev_hash" ]; then
    write_blocked "stalled: pane unchanged since the previous check" "$at" "$screen"
    exit 0
  fi
  prev_hash=$hash
done
exit 0
