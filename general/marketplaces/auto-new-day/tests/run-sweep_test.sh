#!/usr/bin/env bash
# Runs run-sweep.sh and launch-auto-new-day.sh against a fake claude in throwaway
# tmux servers (own socket dir, fixtest-* sessions) and scratch state dirs.
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ENG="$(dirname "$HERE")"
FIX="$HERE/fixtures/run-sweep"
SCRATCH=$(mktemp -d)
chmod 755 "$SCRATCH"
export TMUX_TMPDIR="$SCRATCH/tmux"
mkdir -p "$TMUX_TMPDIR"
unset TMUX TMUX_PANE DISPLAY WAYLAND_DISPLAY INVOCATION_ID DBUS_SESSION_BUS_ADDRESS
DATE=$(TZ=UTC date +%F)
failures=0

cleanup() {
  tmux kill-server 2>/dev/null
  rm -rf "$SCRATCH"
}
trap cleanup EXIT

check() {
  local name=$1
  shift
  if "$@"; then
    echo "  ok   $name"
  else
    echo "  FAIL $name"
    failures=$((failures + 1))
  fi
}

# $1=seconds, rest=command; polls until the command succeeds
wait_for() {
  local deadline=$((SECONDS + $1))
  shift
  until "$@"; do
    [ "$SECONDS" -lt "$deadline" ] || return 1
    sleep 0.5
  done
}

# $1=case name, $2=fake claude mode, rest=extra env (NAME=value). Sets CASE_DIR.
run_case() {
  local name=$1 mode=$2
  shift 2
  CASE_DIR="$SCRATCH/$name"
  mkdir -p "$CASE_DIR/state" "$CASE_DIR/claude-config"
  local kv
  {
    for kv in "PATH=$FIX/bin:$PATH" "SHELL=/bin/sh" "CLAUDE_CONFIG_DIR=$CASE_DIR/claude-config" \
      "AUTO_NEW_DAY_STATE_DIR=$CASE_DIR/state" "AUTO_NEW_DAY_PROFILE=$FIX/profile.json" \
      "AUTO_NEW_DAY_PRE_SWEEP_DIR=$FIX/pre-sweep.d" "AUTO_NEW_DAY_NOTIFY_CMD=$FIX/bin/fake-notify" \
      "AUTO_NEW_DAY_SWEEP_POLL_SEC=1" "AUTO_NEW_DAY_SWEEP_IDLE_SEC=3" "AUTO_NEW_DAY_SWEEP_TIMEOUT_SEC=6" \
      "FAKE_CLAUDE_MODE=$mode" "FAKE_CLAUDE_LOG=$CASE_DIR/claude.log" "FAKE_NOTIFY_LOG=$CASE_DIR/notify.log" \
      "FAKE_REPORT=$CASE_DIR/state/dates/$DATE-report.md" "$@"; do
      printf 'export %s=%q\n' "${kv%%=*}" "${kv#*=}"
    done
  } >"$CASE_DIR/env"
  tmux new-session -d -s "fixtest-sweep-$name" -x 200 -y 50 \
    ". $CASE_DIR/env && exec $ENG/scripts/run-sweep.sh --session-id 11111111-2222-3333-4444-$name --status-file $CASE_DIR/status.json --expect-report -- /fake:new-day"
  wait_for 40 test -s "$CASE_DIR/status.json" || echo "  (timed out waiting for status of $name)"
}

status_is() { jq -e "$1" "$CASE_DIR/status.json" >/dev/null 2>&1; }
report_has() { grep -q "$1" "$CASE_DIR/state/dates/$DATE-report.md" 2>/dev/null; }
resumed() { wait_for 10 grep -q "^RESUME 11111111-2222-3333-4444-$1" "$CASE_DIR/claude.log"; }
pane_runs() { ps -t "$(tmux display-message -p -t "fixtest-sweep-$1" '#{pane_tty}')" -o args= | grep -q -- "$2"; }
notified() { grep -q "$1" "$CASE_DIR/notify.log" 2>/dev/null; }
not_notified() { [ ! -s "$CASE_DIR/notify.log" ]; }

echo "case: ok"
run_case ok ok
check "status ok" status_is '.ok == true'
check "jsonl written" grep -q '"type":"result"' "$CASE_DIR/state/dates/$DATE/sweep.jsonl"
check "sweep env exported" grep -q ENV_OK "$CASE_DIR/claude.log"
check "caps from profile" grep -q -- '--max-turns 7 --max-budget-usd 1' "$CASE_DIR/claude.log"
check "pre-sweep warning in report" report_has 'fixture warning'
check "no notification" not_notified
check "resumed same session" resumed ok
check "pane runs the resume" pane_runs ok "claude --dangerously-skip-permissions --resume 11111111-2222-3333-4444-ok"

echo "case: fail"
run_case fail fail
check "status failed" status_is '.ok == false and (.reason | test("no result"))'
check "report warns" report_has 'sweep FAILED: claude exited 1'
check "report names last tool" report_has 'last tool: Bash'
check "notified" notified 'sweep failed'
check "resumed same session" resumed fail
check "pane runs the resume" pane_runs fail "claude --dangerously-skip-permissions --resume 11111111-2222-3333-4444-fail"

echo "case: hang (idle watchdog)"
run_case hang hang
check "status stalled" status_is '.reason | test("stalled")'
check "report warns" report_has 'sweep FAILED: stalled'
check "notified" notified 'stalled'
check "resumed same session" resumed hang

echo "case: slow (timeout watchdog)"
run_case slow slow
check "status timed out" status_is '.reason | test("timed out")'
check "notified" notified 'timed out'
check "resumed same session" resumed slow

echo "case: noreport"
run_case noreport noreport
check "status no report" status_is '.reason | test("no report")'
check "report created with warnings" report_has 'The sweep wrote no report'
check "notified" notified 'no report'

echo "case: preflight fails"
run_case preflight ok AUTO_NEW_DAY_PROFILE=/nonexistent/profile.json
check "status preflight" status_is '.reason | test("preflight: profile not readable")'
check "claude never ran" test ! -e "$CASE_DIR/claude.log"
check "notified" notified 'preflight'
check "pane stays open in a shell" pane_runs preflight "^/bin/sh -l"

echo "case: lock held"
mkdir -p "$SCRATCH/locked/state"
flock "$SCRATCH/locked/state/.sweep.lock" sleep 30 &
holder=$!
sleep 0.5
run_case locked ok AUTO_NEW_DAY_SWEEP_LOCK_WAIT_SEC=1
check "status lock" status_is '.reason | test("another sweep holds")'
check "claude never ran" test ! -e "$CASE_DIR/claude.log"
kill "$holder" 2>/dev/null

echo "case: launcher (no display, waits for the sweep)"
tmux kill-server 2>/dev/null
L="$SCRATCH/launcher"
mkdir -p "$L/state" "$L/cache" "$L/claude-config"
(
  cd "$L" || exit 1
  PATH="$FIX/bin:$PATH" SHELL=/bin/sh XDG_CACHE_HOME="$L/cache" CLAUDE_CONFIG_DIR="$L/claude-config" \
    AUTO_NEW_DAY_SESSION=fixtest-sweep-launcher AUTO_NEW_DAY_WAIT=1 AUTO_NEW_DAY_WAIT_POLL_SEC=1 \
    AUTO_NEW_DAY_STATE_DIR="$L/state" AUTO_NEW_DAY_WORKING_ROOT="$L" AUTO_NEW_DAY_PROFILE="$FIX/profile.json" \
    AUTO_NEW_DAY_SLASH=/fake:new-day AUTO_NEW_DAY_NOTIFY_CMD="$FIX/bin/fake-notify" \
    FAKE_CLAUDE_MODE=ok FAKE_CLAUDE_LOG="$L/claude.log" FAKE_NOTIFY_LOG="$L/notify.log" \
    FAKE_REPORT="$L/state/dates/$DATE-report.md" \
    timeout 60 "$ENG/scripts/launch-auto-new-day.sh" >"$L/launcher.out" 2>&1
  echo $? >"$L/rc"
)
check "launcher exit 0" grep -qx 0 "$L/rc"
grep -qx 0 "$L/rc" || sed 's/^/    /' "$L/launcher.out"
check "launcher logged attach hint" grep -q 'tmux attach -t fixtest-sweep-launcher' "$L/launcher.out"
check "slash command reached claude" grep -q -- '-p /fake:new-day --session-id' "$L/claude.log"
check "launcher session resumed" wait_for 10 grep -q '^RESUME ' "$L/claude.log"
check "lock file kept" test -e "$L/state/.sweep.lock"

echo "case: launcher refuses while a sweep holds the lock"
flock "$L/state/.sweep.lock" sleep 30 &
holder=$!
sleep 0.5
PATH="$FIX/bin:$PATH" XDG_CACHE_HOME="$L/cache" AUTO_NEW_DAY_SESSION=fixtest-sweep-launcher \
  AUTO_NEW_DAY_STATE_DIR="$L/state" AUTO_NEW_DAY_WAIT=1 AUTO_NEW_DAY_NOTIFY_CMD="$FIX/bin/fake-notify" \
  FAKE_NOTIFY_LOG="$L/notify.log" timeout 20 "$ENG/scripts/launch-auto-new-day.sh" >"$L/launcher2.out" 2>&1
check "second launch exits non-zero" test $? -eq 1
check "second launch says why" grep -q 'already running' "$L/launcher2.out"
check "running session not killed" tmux has-session -t fixtest-sweep-launcher
check "second launch notified" grep -q 'launcher failed' "$L/notify.log"
kill "$holder" 2>/dev/null

if [ "$failures" -gt 0 ]; then
  echo "FAILED: $failures check(s)"
  exit 1
fi
echo "PASS"
