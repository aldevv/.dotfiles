#!/usr/bin/env bash
# Hold a dispatch window until fewer than <cap> workers are busy, then claim a
# slot by setting @and_slot on this pane. tmux-dispatch.sh runs it in the
# window before bootstrap-window.sh, so a queued worker does no git or build
# work while it waits.
#
# Usage: slot-wait.sh <cap> [--pane <id>]
#   cap     most busy workers at once; 0 claims at once (no cap).
#   --pane  pane to claim for (default $TMUX_PANE).
#
# A pane holds a slot while all of these are true:
#   - it has @and_slot, set less than SLOT_MAX_AGE_MIN minutes ago (default 120)
#   - it is alive and its bootstrap was not blocked
#   - its item (@and_item_prefix) has no done.json, blocked.md or failed.json
#   - once launched (@and_launched), a claude process still runs in it
# Checks every SLOT_POLL_SECS seconds (default 15). Claims are serialized
# with flock, so two queued windows never take the same free slot.

set -uo pipefail

CAP=${1:-}
shift || true
PANE=${TMUX_PANE:-}
while [ $# -gt 0 ]; do
  case "$1" in
    --pane) PANE=${2:-}; shift 2 ;;
    *) echo "slot-wait.sh: unknown arg: $1" >&2; exit 2 ;;
  esac
done
if ! [[ "$CAP" =~ ^[0-9]+$ ]] || [ -z "$PANE" ]; then
  sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
fi

MAX_AGE=$(( ${SLOT_MAX_AGE_MIN:-120} * 60 ))
POLL=${SLOT_POLL_SECS:-15}
LOCK="${TMUX_TMPDIR:-/tmp}/auto-new-day-slots-$(id -u).lock"

claim() { tmux set-option -p -t "$PANE" @and_slot "$(date +%s)"; }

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

# $1=item prefix; true when the item already wrote a final outcome file.
has_outcome() {
  [ -n "$1" ] || return 1
  [ -e "$1.done.json" ] || [ -e "$1.blocked.md" ] || [ -e "$1.failed.json" ]
}

# Prints how many other panes hold a slot.
busy_count() {
  local now n=0 id pid dead slot prefix boot launched
  now=$(date +%s)
  while IFS='|' read -r id pid dead slot prefix boot launched; do
    [ "$id" = "$PANE" ] && continue
    [ -n "$slot" ] && [ "$dead" != 1 ] && [ "$boot" != blocked ] || continue
    [ $((now - slot)) -lt "$MAX_AGE" ] || continue
    has_outcome "$prefix" && continue
    if [ -n "$launched" ] && ! has_claude_process "$pid"; then continue; fi
    n=$((n + 1))
  done < <(tmux list-panes -a -F '#{pane_id}|#{pane_pid}|#{pane_dead}|#{@and_slot}|#{@and_item_prefix}|#{@and_bootstrap}|#{@and_launched}')
  echo "$n"
}

if [ "$CAP" = 0 ]; then
  claim
  exit 0
fi

last=""
while :; do
  exec 9>"$LOCK"
  flock 9
  busy=$(busy_count)
  if [ "$busy" -lt "$CAP" ]; then
    claim
    exec 9>&-
    exit 0
  fi
  exec 9>&-
  if [ "$busy" != "$last" ]; then
    echo "auto-new-day: waiting for a worker slot ($busy/$CAP busy)"
    last=$busy
  fi
  sleep "$POLL"
done
