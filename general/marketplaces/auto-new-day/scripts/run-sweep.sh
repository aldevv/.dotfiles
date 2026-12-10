#!/usr/bin/env bash
# Runs the sweep headless inside the AUTO-new-day sweep pane:
#   lock -> preflight -> state migrate + legacy cleanup -> prune -> pre-sweep hooks -> `claude -p` (capped, watched)
#   -> on failure: report warnings + notify -> interactive `claude --resume` in the same pane.
# The pane must stay open whatever happens, so errors never abort the script (no `set -e`).
#
# Usage: run-sweep.sh [--session-id <uuid>] [--status-file <file>] [--expect-report] -- <prompt...>
# Env: AUTO_NEW_DAY_STATE_DIR, AUTO_NEW_DAY_PROFILE, AUTO_NEW_DAY_TZ, AUTO_NEW_DAY_PRE_SWEEP_DIR,
#      AUTO_NEW_DAY_SWEEP_{MAX_TURNS,MAX_BUDGET_USD,TIMEOUT_MIN,IDLE_MIN,TIMEOUT_SEC,IDLE_SEC,POLL_SEC,LOCK_WAIT_SEC},
#      AUTO_NEW_DAY_NOTIFY_CMD (called as: <cmd> <title> <body>).
set -uo pipefail

SCRIPTS="$(CDPATH= cd "$(dirname "$0")" && pwd)"
STATE_DIR="${AUTO_NEW_DAY_STATE_DIR:-$HOME/.local/state/auto-new-day}"
PROFILE="${AUTO_NEW_DAY_PROFILE:-$HOME/.config/auto-new-day/profile.json}"
SESSION_ID=""
STATUS_FILE=""
EXPECT_REPORT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --session-id)
      SESSION_ID="$2"
      shift
      ;;
    --status-file)
      STATUS_FILE="$2"
      shift
      ;;
    --expect-report) EXPECT_REPORT=1 ;;
    --)
      shift
      break
      ;;
    *) break ;;
  esac
  shift
done
PROMPT="$*"
[ -n "$SESSION_ID" ] || SESSION_ID=$(cat /proc/sys/kernel/random/uuid)

# $1=jq path into the profile; prints nothing when unset or unreadable
pget() { jq -r "$1 // empty" "$PROFILE" 2>/dev/null; }

TZ_NAME="${AUTO_NEW_DAY_TZ:-$(pget .tz)}"
DATE=$(if [ -n "$TZ_NAME" ]; then TZ="$TZ_NAME" date +%F; else date +%F; fi)
DATE_DIR="$STATE_DIR/dates/$DATE"
JSONL="$DATE_DIR/sweep.jsonl"
ERR_LOG="$DATE_DIR/sweep.stderr.log"
RUN_LOG="$DATE_DIR/sweep-run.log"
REPORT="$STATE_DIR/dates/$DATE-report.md"
LOCK_FILE="$STATE_DIR/.sweep.lock"
mkdir -p "$DATE_DIR"
STATE_DIR="$(CDPATH= cd "$STATE_DIR" && pwd)"
export AUTO_NEW_DAY_STATE_DIR="$STATE_DIR" AUTO_NEW_DAY_SWEEP=1

MAX_TURNS="${AUTO_NEW_DAY_SWEEP_MAX_TURNS:-$(pget .caps.sweep_max_turns)}"
MAX_BUDGET="${AUTO_NEW_DAY_SWEEP_MAX_BUDGET_USD:-$(pget .caps.sweep_max_budget_usd)}"
TIMEOUT_MIN="${AUTO_NEW_DAY_SWEEP_TIMEOUT_MIN:-$(pget .caps.sweep_timeout_min)}"
IDLE_MIN="${AUTO_NEW_DAY_SWEEP_IDLE_MIN:-$(pget .caps.sweep_idle_min)}"
MAX_TURNS="${MAX_TURNS:-600}"
MAX_BUDGET="${MAX_BUDGET:-200}"
TIMEOUT_MIN="${TIMEOUT_MIN:-180}"
IDLE_MIN="${IDLE_MIN:-20}"
TIMEOUT_SEC="${AUTO_NEW_DAY_SWEEP_TIMEOUT_SEC:-$((TIMEOUT_MIN * 60))}"
IDLE_SEC="${AUTO_NEW_DAY_SWEEP_IDLE_SEC:-$((IDLE_MIN * 60))}"
POLL_SEC="${AUTO_NEW_DAY_SWEEP_POLL_SEC:-10}"

WARNINGS=()
FAILURE=""

say() { printf '[%s] %s\n' "$(date +%T)" "$*" | tee -a "$RUN_LOG"; }

notify() {
  local title=$1 body=$2
  touch "$STATE_DIR/.sweep-notified"
  if [ -n "${AUTO_NEW_DAY_NOTIFY_CMD:-}" ]; then
    $AUTO_NEW_DAY_NOTIFY_CMD "$title" "$body" || say "notify command failed"
    return
  fi
  notify-send -u critical -a auto-new-day "$title" "$body" 2>/dev/null || say "notify-send failed (no notification bus?)"
}

# Appends the warnings (and failure) to the day's report, creating it when the sweep wrote none.
write_warnings() {
  [ -n "$FAILURE" ] || [ ${#WARNINGS[@]} -gt 0 ] || return 0
  [ -f "$REPORT" ] || printf '# auto-new-day %s\n\nThe sweep wrote no report.\n' "$DATE" >"$REPORT"
  {
    printf '\nwarnings:\n'
    [ -n "$FAILURE" ] && printf -- '- sweep FAILED: %s\n' "$FAILURE"
    local w
    for w in "${WARNINGS[@]}"; do printf -- '- %s\n' "$w"; done
  } >>"$REPORT"
}

write_status() {
  [ -n "$STATUS_FILE" ] || return 0
  mkdir -p "$(dirname "$STATUS_FILE")"
  jq -n --arg reason "$FAILURE" --arg sid "$SESSION_ID" --arg date "$DATE" --arg jsonl "$JSONL" --arg report "$REPORT" \
    '{ok: ($reason == ""), reason: $reason, session_id: $sid, date: $date, jsonl: $jsonl, report: $report}' >"$STATUS_FILE"
}

# Records the outcome, tells the operator on failure, then leaves the pane in an interactive session.
finish() {
  local has_session=$1
  write_warnings
  write_status
  exec 9>&-
  if [ -n "$FAILURE" ]; then
    say "sweep FAILED: $FAILURE"
    notify "auto-new-day sweep failed ($DATE)" "$FAILURE. tmux attach -t AUTO-new-day"
  else
    say "sweep finished OK"
  fi
  say "log: $JSONL"
  if [ "$has_session" = 1 ]; then
    say "resuming session: claude --resume $SESSION_ID"
    claude --dangerously-skip-permissions --resume "$SESSION_ID"
  fi
  exec "${SHELL:-/bin/bash}" -l
}

run_pre_steps() {
  if [ -f "$STATE_DIR/state.json" ]; then
    say "state.sh migrate"
    "$SCRIPTS/state.sh" --state "$STATE_DIR/state.json" migrate >>"$RUN_LOG" 2>&1 || WARNINGS+=("state.sh migrate failed (exit $?), see $RUN_LOG")
  fi
  say "legacy-cleanup.sh"
  "$SCRIPTS/legacy-cleanup.sh" --state-dir "$STATE_DIR" >>"$RUN_LOG" 2>&1 || WARNINGS+=("legacy-cleanup.sh failed (exit $?), see $RUN_LOG")
  if [ -x "$SCRIPTS/prune-state.sh" ]; then
    say "prune-state.sh"
    "$SCRIPTS/prune-state.sh" --state-dir "$STATE_DIR" >>"$RUN_LOG" 2>&1 || WARNINGS+=("prune-state.sh failed (exit $?), see $RUN_LOG")
  fi
  local dir="${AUTO_NEW_DAY_PRE_SWEEP_DIR:-$(pget .pre_sweep_dir)}"
  [ -n "$dir" ] || return 0
  [ -d "$dir" ] || {
    WARNINGS+=("pre-sweep dir missing: $dir")
    return 0
  }
  local step out rc line
  for step in "$dir"/*; do
    [ -f "$step" ] && [ -x "$step" ] || continue
    say "pre-sweep: $(basename "$step")"
    out=$(AUTO_NEW_DAY_STATE_DIR="$STATE_DIR" AUTO_NEW_DAY_PROFILE="$PROFILE" AUTO_NEW_DAY_DATE="$DATE" "$step" 2>&1)
    rc=$?
    printf '%s\n' "$out" | tee -a "$RUN_LOG"
    while IFS= read -r line; do
      case "$line" in WARN:*) WARNINGS+=("$(basename "$step"): ${line#WARN: }") ;; esac
    done <<<"$out"
    [ "$rc" -eq 0 ] || WARNINGS+=("pre-sweep $(basename "$step") failed (exit $rc), see $RUN_LOG")
  done
}

RENDER='fromjson? | ("[" + (now | localtime | strftime("%H:%M:%S")) + "] ") as $t |
  if .type == "assistant" then
    .message.content[]? |
    if .type == "text" then $t + (.text | gsub("\n"; " ") | .[0:300])
    elif .type == "tool_use" then $t + "-> " + .name + " " + ((.input.command // .input.skill // .input.file_path // .input.description // (.input | tostring)) | tostring | gsub("\n"; " ") | .[0:160])
    else empty end
  elif .type == "system" and .subtype == "init" then $t + "session " + .session_id
  elif .type == "result" then $t + "result: \(.subtype) turns=\(.num_turns) cost=$\(.total_cost_usd // 0)\n\n\(.result // "")"
  else empty end'

# $1=pid of the claude process group leader. Kills it on timeout or idle output; prints the reason.
watch_run() {
  local pid=$1 started=$SECONDS now idle_for
  while kill -0 "$pid" 2>/dev/null; do
    sleep "$POLL_SEC"
    now=$(date +%s)
    idle_for=$((now - $(stat -c %Y "$JSONL")))
    if [ $((SECONDS - started)) -ge "$TIMEOUT_SEC" ]; then
      echo "timed out after ${TIMEOUT_SEC}s"
    elif [ "$idle_for" -ge "$IDLE_SEC" ]; then
      echo "stalled: no output for ${IDLE_SEC}s"
    else
      continue
    fi
    kill -TERM -- "-$pid" 2>/dev/null
    sleep 5
    kill -KILL -- "-$pid" 2>/dev/null
    return
  done
}

last_tool() {
  tail -c "+$((START_BYTES + 1))" "$JSONL" | jq -Rr 'fromjson? | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use") | "\(.name) \(.input | tostring | .[0:120])"' 2>/dev/null | tail -n 1
}

exec 9>>"$LOCK_FILE"
if ! flock -w "${AUTO_NEW_DAY_SWEEP_LOCK_WAIT_SEC:-120}" 9; then
  FAILURE="another sweep holds $LOCK_FILE"
  finish 0
fi

say "sweep $DATE session $SESSION_ID: $PROMPT"
say "caps: turns=$MAX_TURNS budget=\$$MAX_BUDGET timeout=${TIMEOUT_SEC}s idle=${IDLE_SEC}s"

preflight_out=$("$SCRIPTS/preflight.sh" --profile "$PROFILE" 2>&1)
preflight_rc=$?
[ -n "$preflight_out" ] && printf '%s\n' "$preflight_out" | tee -a "$RUN_LOG"
while IFS= read -r line; do
  case "$line" in WARN:*) WARNINGS+=("preflight: ${line#WARN: }") ;; esac
done <<<"$preflight_out"
if [ "$preflight_rc" -ne 0 ]; then
  FAILURE="preflight: $(grep '^FAIL:' <<<"$preflight_out" | sed 's/^FAIL: //' | paste -sd ';' -)"
  finish 0
fi

run_pre_steps

touch "$JSONL"
START_BYTES=$(stat -c %s "$JSONL")
setsid claude -p "$PROMPT" --session-id "$SESSION_ID" --output-format stream-json --verbose \
  --max-turns "$MAX_TURNS" --max-budget-usd "$MAX_BUDGET" --dangerously-skip-permissions \
  </dev/null >>"$JSONL" 2> >(tee -a "$ERR_LOG" >&2) &
CLAUDE_PID=$!
tail -c "+$((START_BYTES + 1))" -F --pid="$CLAUDE_PID" "$JSONL" 2>/dev/null | jq -Rr --unbuffered "$RENDER" &
RENDER_PID=$!

watchdog_reason=$(watch_run "$CLAUDE_PID")
wait "$CLAUDE_PID"
claude_rc=$?
sleep 1
kill "$RENDER_PID" 2>/dev/null

result=$(tail -c "+$((START_BYTES + 1))" "$JSONL" | jq -Rc 'fromjson? | select(.type == "result")' 2>/dev/null | tail -n 1)
result_kind=$(jq -r 'if .is_error then "error" else .subtype end' <<<"${result:-null}" 2>/dev/null)
if [ -n "$watchdog_reason" ]; then
  FAILURE="$watchdog_reason"
elif [ -z "$result" ]; then
  FAILURE="claude exited $claude_rc with no result"
elif [ "$result_kind" != success ]; then
  FAILURE="claude result: $result_kind (exit $claude_rc)"
elif [ "$EXPECT_REPORT" = 1 ] && [ ! -f "$REPORT" ]; then
  FAILURE="sweep finished but wrote no report"
fi
if [ -n "$FAILURE" ]; then
  tool=$(last_tool)
  [ -n "$tool" ] && FAILURE="$FAILURE; last tool: $tool"
  FAILURE="$FAILURE; resume: claude --resume $SESSION_ID"
fi

has_session=0
[ "$(stat -c %s "$JSONL")" -gt "$START_BYTES" ] && has_session=1
finish "$has_session"
