#!/usr/bin/env bash
# prs-status inbox delivery (typed into idle panes, queued for busy ones, blocked after 2 tries)
# and the Stop hook that consumes the queue. Uses throwaway fixtest-* tmux sessions.
. "$(dirname "$0")/lib.sh"

T="$(scratch)"
SESSION="fixtest-inbox-$$"
trap 'tmux kill-session -t "=$SESSION" 2>/dev/null; rm -rf "$T"' EXIT
STATE="$T/state"
TODAY="$(date +%F)"
DISPATCH="$STATE/dates/$TODAY/dispatch"
FAKE="$FIXTURES/inbox/fake-claude.sh"

run_prs() {
  env -u GH_TOKEN AUTO_NEW_DAY_STATE_DIR="$STATE" AUTO_NEW_DAY_PROFILE="$T/none.json" AUTO_NEW_DAY_WORKING_ROOT="$T/no-checkouts" \
    PRS_STATUS_SESSION_RE="^$SESSION:" PRS_STATUS_CURRENT_FILE="$T/current.json" "$SCRIPTS/prs-status" "$@"
}

# $1=letter, $2=item, $3=fake mode; makes repo$1 on branch <item>-fix and a fake claude window for it.
add_window() {
  local letter=$1 item=$2 mode=$3 repo="$T/repo$1"
  git init -q -b "${item,,}-fix" "$repo"
  git -C "$repo" remote add origin "https://example.com/o/repo$letter.git"
  if tmux has-session -t "=$SESSION" 2>/dev/null; then
    tmux new-window -d -t "=$SESSION:" -n "$item-repo$letter#1" -c "$repo" "exec -a claude bash '$FAKE' $mode '$T/typed-$letter.log'"
  else
    tmux new-session -d -s "$SESSION" -x 120 -y 20 -n "$item-repo$letter#1" -c "$repo" "exec -a claude bash '$FAKE' $mode '$T/typed-$letter.log'"
  fi
}

pane_of() { tmux list-panes -a -F '#{window_name} #{pane_id}' | awk -v w="$1" '$1 == w {print $2}'; }

# $1=comment time; writes the reduced PR list prs-status reads, one PR per fake window.
write_current() {
  jq -n --arg at "$1" '[("A", "B", "C") as $l | {
      url: "https://example.com/o/repo\($l)/pull/1", number: 1, title: "x", repo: "repo\($l)",
      branch: ({A: "abc-1-fix", B: "abc-2-fix", C: "abc-3-fix"}[$l]), mergeable: "MERGEABLE", ci: "SUCCESS",
      human: (if $at == "" then [] else [{who: "reviewer", at: $at}] end), lastHumanAt: $at, lastHumanBy: "reviewer"}]' >"$T/current.json"
}

add_window A ABC-1 idle
add_window B ABC-2 busy
add_window C ABC-3 dialog
sleep 1

write_current ""
run_prs --baseline
write_current "2026-01-02T00:00:00Z"
run_prs --dispatch >"$T/out1" 2>&1

assert_eq "idle pane got the event typed" "1" "$(grep -c '^\[[0-9a-f]*\] prs-status: new activity on https://example.com/o/repoA/pull/1' "$T/typed-A.log" 2>/dev/null || echo 0)"
assert_eq "idle pane event consumed via keys" "keys" "$(jq -r .via "$DISPATCH/ABC-1.inbox.jsonl")"
assert_eq "busy pane event queued, not typed" "null 0" "$(jq -r '"\(.consumed_at) \(.attempts)"' "$DISPATCH/ABC-2.inbox.jsonl")"
assert_eq "busy pane typed nothing" "no" "$([ -s "$T/typed-B.log" ] && echo yes || echo no)"
assert_eq "dialog pane counted a failed try" "1" "$(jq -r .attempts "$DISPATCH/ABC-3.inbox.jsonl")"
assert_eq "no blocked.md after one try" "no" "$([ -f "$DISPATCH/ABC-3.blocked.md" ] && echo yes || echo no)"
assert_eq "cache advanced (no re-send next tick)" "2026-01-02T00:00:00Z" "$(jq -r '."https://example.com/o/repoA/pull/1".lastHumanAt' "$STATE/prs-status.json")"

run_prs --dispatch >"$T/out2" 2>&1
assert_eq "second tick: idle pane not re-typed" "1" "$(grep -c 'prs-status: new activity' "$T/typed-A.log")"
assert_eq "second tick: no duplicate inbox line" "1" "$(grep -c . "$DISPATCH/ABC-1.inbox.jsonl")"
assert_eq "second tick: dialog pane blocked.md written" "yes" "$([ -f "$DISPATCH/ABC-3.blocked.md" ] && echo yes || echo no)"
run_prs --dispatch >"$T/out3" 2>&1
assert_eq "third tick: dialog pane not tried again" "2" "$(jq -r .attempts "$DISPATCH/ABC-3.inbox.jsonl")"

# Stop hook: the busy pane's claude gets its queued event when its turn ends, exactly once.
stop_hook() { echo '{"stop_hook_active": false}' | env -u AUTO_NEW_DAY_TICKET AUTO_NEW_DAY_DATE_DIR="$STATE/dates/$TODAY" AUTO_NEW_DAY_TMUX_SESSION="$2" TMUX_PANE="$1" python3 "$SCRIPTS/inbox-hook.py"; }
pane_b="$(pane_of 'ABC-2-repoB#1')"
out="$(stop_hook "$pane_b" AUTO-inreview)"
assert_eq "stop hook blocks with the event" "block" "$(jq -r .decision <<<"$out")"
assert_eq "stop hook reason carries the event text" "1" "$(jq -r .reason <<<"$out" | grep -c 'repoB/pull/1')"
assert_eq "stop hook marks consumed" "stop-hook" "$(jq -r .via "$DISPATCH/ABC-2.inbox.jsonl")"
assert_eq "stop hook second run is silent" "" "$(stop_hook "$pane_b" AUTO-inreview)"
assert_eq "stop hook ignores other panes" "" "$(stop_hook "%999999" AUTO-inreview)"
assert_eq "stop hook silent outside AUTO sessions" "" "$(stop_hook "$(pane_of 'ABC-3-repoC#1')" work)"

# While the sweep holds its lock, --dispatch leaves everything alone; --baseline still runs.
write_current "2026-01-03T00:00:00Z"
flock "$STATE/.sweep.lock" sleep 5 &
sleep 0.5
run_prs --dispatch >"$T/out4" 2>&1
assert_eq "dispatch skipped while sweep runs" "2026-01-02T00:00:00Z" "$(jq -r '."https://example.com/o/repoA/pull/1".lastHumanAt' "$STATE/prs-status.json")"
assert_eq "skip is logged" "1" "$(grep -c 'sweep is running' "$STATE/prs-status.log")"
run_prs --baseline
assert_eq "baseline still runs under the lock" "2026-01-03T00:00:00Z" "$(jq -r '."https://example.com/o/repoA/pull/1".lastHumanAt' "$STATE/prs-status.json")"
wait

# Approval: an idle window gets a dedicated APPROVED message; a PR with no window spawns nothing.
jq -n '[{url: "https://example.com/o/repoA/pull/1", number: 1, title: "x", repo: "repoA", branch: "abc-1-fix",
    mergeable: "MERGEABLE", ci: "SUCCESS", human: [{who: "lead", at: "2026-01-04T00:00:00Z", state: "APPROVED"}],
    lastHumanAt: "2026-01-04T00:00:00Z", lastHumanBy: "lead"},
  {url: "https://example.com/o/repoZ/pull/9", number: 9, title: "x", repo: "repoZ", branch: "abc-9-fix",
    mergeable: "MERGEABLE", ci: "SUCCESS", human: [{who: "lead", at: "2026-01-04T00:00:00Z", state: "APPROVED"}],
    lastHumanAt: "2026-01-04T00:00:00Z", lastHumanBy: "lead"}]' >"$T/current.json"
jq '. + {"https://example.com/o/repoZ/pull/9": {url: "https://example.com/o/repoZ/pull/9", lastHumanAt: "2026-01-03T00:00:00Z", ci: "SUCCESS", mergeable: "MERGEABLE"}}' "$STATE/prs-status.json" >"$T/c.json" && mv "$T/c.json" "$STATE/prs-status.json"
run_prs --dispatch >"$T/out5" 2>&1
sleep 1
assert_eq "approval queued with APPROVED message" "1" "$(grep -c 'prs-status: APPROVED by lead on https://example.com/o/repoA/pull/1' "$DISPATCH/ABC-1.inbox.jsonl")"
assert_eq "approval with no window spawns nothing" "1" "$(grep -c 'approved: https://example.com/o/repoZ/pull/9' "$T/out5")"
assert_eq "no window spawned for approval" "0" "$(tmux list-windows -a -F '#W' | grep -c 'repoZ')"

finish
