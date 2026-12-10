#!/usr/bin/env bash
# gc-stale-windows.sh keeps the sweep sessions and windows with a live loop.json,
# closes other old AUTO-* windows. Private tmux server; GC_TODAY=tomorrow makes every window "old".
source "$(dirname "$0")/lib.sh"

S=$(scratch)
export TMUX_TMPDIR="$S/tmux" HOME="$S/home" AUTO_NEW_DAY_STATE_DIR="$S/state"
mkdir -p "$TMUX_TMPDIR" "$HOME/.claude/sessions" "$S/state/dates/2026-01-01/dispatch"
unset TMUX TMUX_PANE
trap 'tmux kill-server 2>/dev/null; rm -rf "$S"' EXIT
for s in AUTO-new-day AUTO-new-day-prev-monday AUTO-inprogress; do tmux -f /dev/null new-session -d -s "$s" -n w1 "sleep 60"; done
tmux new-window -t '=AUTO-inprogress:' -n 'ABC-1-repo' "sleep 60"
tmux new-window -t '=AUTO-inprogress:' -n 'ABC-2-repo' "sleep 60"
echo '{"cronId": "c1", "window": "ABC-1-repo", "startedAt": "x"}' >"$S/state/dates/2026-01-01/dispatch/ABC-1.loop.json"

out=$(GC_TODAY=$(date -d tomorrow +%F) "$SCRIPTS/gc-stale-windows.sh")
assert_eq "window with a loop.json is kept" 1 "$(grep -c '^kept-loop AUTO-inprogress:ABC-1-repo' <<<"$out")"
assert_eq "other old windows close" "closed AUTO-inprogress:ABC-2-repo|closed AUTO-inprogress:w1" \
  "$(grep '^closed' <<<"$out" | awk '{print $1, $2}' | sort | paste -sd'|')"
assert_eq "sweep sessions untouched" "AUTO-inprogress AUTO-new-day AUTO-new-day-prev-monday" \
  "$(tmux list-sessions -F '#{session_name}' | sort | paste -sd' ')"
assert_eq "sweep session windows untouched" 2 "$(tmux list-windows -a -F '#{session_name}' | grep -c '^AUTO-new-day')"

finish
