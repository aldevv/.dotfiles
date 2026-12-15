#!/usr/bin/env bash
# Checks trust-gate.sh, bootstrap-window.sh's .envrc handling, tmux-dispatch.sh's
# blocked/model/trust behavior and window-watchdog.sh. Runs on a private tmux
# server and scratch dirs only; never touches the real state dir or sessions.
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPTS=$(cd "$HERE/../scripts" && pwd)
FIX="$HERE/fixtures/dispatch"

SCR=$(mktemp -d "${TMPDIR:-/tmp}/dispatch-test.XXXXXX")
export TMUX_TMPDIR="$SCR/tmux"
mkdir -p "$TMUX_TMPDIR"
unset TMUX TMUX_PANE
export XDG_DATA_HOME="$SCR/xdg-data" XDG_CONFIG_HOME="$SCR/xdg-config"
export TRUST_GATE_CLAUDE_JSON="$SCR/claude.json"
export AUTO_NEW_DAY_STATE_DIR="$SCR/state"
export AUTO_NEW_DAY_PROFILE="$SCR/profile.json"
export WATCHDOG_CHECKS=600
export AUTO_NEW_DAY_MAX_WORKERS=0 SLOT_POLL_SECS=1
echo '{"projects":{}}' >"$TRUST_GATE_CLAUDE_JSON"
echo '{"bucket_models":{"fixtest":"sonnet"}}' >"$AUTO_NEW_DAY_PROFILE"
tmux -f /dev/null new-session -d -s fixtest-keep

cleanup() {
  tmux kill-server 2>/dev/null
  pkill -f -- "window-watchdog.sh .*$SCR" 2>/dev/null
  rm -rf "$SCR"
}
trap cleanup EXIT

fails=0
pass() { echo "ok   $1"; }
fail() {
  echo "FAIL $1"
  fails=$((fails + 1))
}
# $1=name, $2=expected, $3=actual
eq() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1 (want [$2] got [$3])"; fi; }
# $1=name, $2=pattern, $3=text
has() { if grep -qE -- "$2" <<<"$3"; then pass "$1"; else fail "$1 (no [$2] in [$3])"; fi; }
# $1=file, $2=seconds; waits for the file to exist.
wait_file() {
  local i
  for ((i = 0; i < $2 * 4; i++)); do
    [ -e "$1" ] && return 0
    sleep 0.25
  done
  return 1
}
trust() { jq --arg p "$1" '.projects[$p].hasTrustDialogAccepted = true' "$TRUST_GATE_CLAUDE_JSON" >"$SCR/cj" && mv "$SCR/cj" "$TRUST_GATE_CLAUDE_JSON"; }

g() { git -c user.email=t@t -c user.name=t -c init.defaultBranch=main "$@"; }

# origin with a committed .claude/settings.json, cloned as the "main checkout"
g init -q --bare "$SCR/origin.git"
g clone -q "$SCR/origin.git" "$SCR/seed" 2>/dev/null
mkdir -p "$SCR/seed/.claude"
echo '{}' >"$SCR/seed/.claude/settings.json"
echo 'export FIXTEST_VAR=1' >"$SCR/seed/.envrc"
g -C "$SCR/seed" add -A && g -C "$SCR/seed" commit -qm init && g -C "$SCR/seed" push -q origin main 2>/dev/null
g clone -q "$SCR/origin.git" "$SCR/main"
MAIN=$(cd "$SCR/main" && pwd -P)

echo "== trust-gate check"
eq "clean clone is safe" "safe" "$("$SCRIPTS/trust-gate.sh" check "$MAIN")"

g -C "$MAIN" worktree add -q "$SCR/wt-clean" -b clean 2>/dev/null
eq "clean worktree is safe" "safe" "$("$SCRIPTS/trust-gate.sh" check "$SCR/wt-clean")"

g -C "$MAIN" worktree add -q "$SCR/wt-claude" -b claude-change 2>/dev/null
echo '{"hooks":{}}' >"$SCR/wt-claude/.claude/settings.json"
g -C "$SCR/wt-claude" commit -qam change
out=$("$SCRIPTS/trust-gate.sh" check "$SCR/wt-claude")
eq "committed .claude change exits 3" "3" "$?"
has "committed .claude change is unsafe" '^unsafe: .*\.claude/settings\.json' "$out"

g -C "$MAIN" worktree add -q "$SCR/wt-mcp" -b mcp 2>/dev/null
echo '{}' >"$SCR/wt-mcp/.mcp.json"
has "untracked .mcp.json is unsafe" '^unsafe: .*\.mcp\.json' "$("$SCRIPTS/trust-gate.sh" check "$SCR/wt-mcp")"

g -C "$MAIN" worktree add -q "$SCR/wt-del" -b del 2>/dev/null
g -C "$SCR/wt-del" rm -q -r .claude && g -C "$SCR/wt-del" commit -qm del
eq "deleting .claude config is safe" "safe" "$("$SCRIPTS/trust-gate.sh" check "$SCR/wt-del")"

mkdir -p "$SCR/plain"
has "untrusted non-git dir is unsafe" '^unsafe: ' "$("$SCRIPTS/trust-gate.sh" check "$SCR/plain")"

trust "$MAIN"
eq "worktree of a trusted main root is trusted even with changes" "trusted" "$("$SCRIPTS/trust-gate.sh" check "$SCR/wt-claude")"
echo '{"projects":{}}' >"$TRUST_GATE_CLAUDE_JSON"

echo "== trust-gate answer"
tmux new-session -d -s fixtest-answer -c "$SCR/wt-clean" "bash '$FIX/fake-trust-dialog.sh' '$SCR/answer.out'"
sleep 1
eq "answer selects Yes" "answered" "$("$SCRIPTS/trust-gate.sh" answer fixtest-answer: --timeout 10)"
wait_file "$SCR/answer.out" 5
eq "dialog saw accept" "accepted" "$(cat "$SCR/answer.out" 2>/dev/null)"
eq "answer on a ready pane is a no-op" "ready" "$("$SCRIPTS/trust-gate.sh" answer fixtest-answer: --timeout 5)"

echo "== bootstrap .envrc + dispatch"
if command -v direnv >/dev/null 2>&1; then
  (cd "$MAIN" && direnv allow . >/dev/null 2>&1)
  DATE_DIR="$SCR/state/dates/2026-01-01"

  # $1=window/item name, $2=repo dir, $3=invocation, $4=session; prints dispatch status
  dispatch() {
    local boot="bash '$SCRIPTS/bootstrap-window.sh' --profile ${PROFILE:-review} --date-dir '$DATE_DIR' --repo-dir '$2' --window '$1' --final-cwd '$2'"
    "$SCRIPTS/tmux-dispatch.sh" "${4:-fixtest-dispatch}" "$1" "$2" "$boot" "$3"
  }

  g -C "$MAIN" worktree add -q "$SCR/wt-same" -b same 2>/dev/null
  eq "identical .envrc: spawned" "spawned" "$(dispatch same "$SCR/wt-same" "echo launched > '$SCR/same.launched'")"
  wait_file "$SCR/same.launched" 15 && pass "identical .envrc: invocation typed" || fail "identical .envrc: invocation typed"
  (cd "$SCR/wt-same" && direnv exec . true >/dev/null 2>&1) && pass "identical .envrc: worktree now allowed" || fail "identical .envrc: worktree now allowed"
  [ ! -e "$DATE_DIR/dispatch/review-same.blocked.md" ] && pass "identical .envrc: no blocked.md" || fail "identical .envrc: no blocked.md"

  g -C "$MAIN" worktree add -q "$SCR/wt-diff" -b diff 2>/dev/null
  echo 'export FIXTEST_VAR=2' >"$SCR/wt-diff/.envrc"
  has "different .envrc, own-work: blocked" '^blocked: .*review-diff\.blocked\.md$' "$(PROFILE=own-work dispatch diff "$SCR/wt-diff" "echo launched > '$SCR/diff.launched'")"
  sleep 2
  [ ! -e "$SCR/diff.launched" ] && pass "different .envrc, own-work: nothing typed" || fail "different .envrc, own-work: nothing typed"
  has "different .envrc, own-work: blocked.md says why" 'envrc failed' "$(cat "$DATE_DIR/dispatch/review-diff.blocked.md" 2>/dev/null)"
  (cd "$SCR/wt-diff" && direnv exec . true >/dev/null 2>&1) && fail "different .envrc: stays not allowed" || pass "different .envrc: stays not allowed"

  g -C "$MAIN" worktree add -q "$SCR/wt-diffrev" -b diffrev 2>/dev/null
  echo 'export FIXTEST_VAR=3' >"$SCR/wt-diffrev/.envrc"
  eq "different .envrc, review: spawned anyway" "spawned" "$(dispatch diffrev "$SCR/wt-diffrev" "echo launched > '$SCR/diffrev.launched'")"
  wait_file "$SCR/diffrev.launched" 15 && pass "different .envrc, review: invocation typed" || fail "different .envrc, review: invocation typed"
  (cd "$SCR/wt-diffrev" && direnv exec . true >/dev/null 2>&1) && fail "different .envrc, review: stays not allowed" || pass "different .envrc, review: stays not allowed"

  (cd "$MAIN" && direnv deny . >/dev/null 2>&1)
  g -C "$MAIN" worktree add -q "$SCR/wt-mainblocked" -b mainblocked 2>/dev/null
  has "main .envrc not allowed, own-work: blocked" '^blocked: ' "$(PROFILE=own-work dispatch mainblocked "$SCR/wt-mainblocked" "echo launched > '$SCR/mb.launched'")"
  (cd "$MAIN" && direnv allow . >/dev/null 2>&1)

  echo 'export FIXTEST_VAR=1' >"$SCR/wt-claude/.envrc"
  (cd "$SCR/wt-claude" && direnv allow . >/dev/null 2>&1)
  has "unsafe .claude change, own-work: blocked" '^blocked: .*review-claude\.blocked\.md$' "$(PROFILE=own-work dispatch claude "$SCR/wt-claude" "echo launched > '$SCR/claude.launched'")"
  has "unsafe .claude change, own-work: blocked.md says why" '\.claude/\.mcp\.json changes' "$(cat "$DATE_DIR/dispatch/review-claude.blocked.md" 2>/dev/null)"
  sleep 1
  [ ! -e "$SCR/claude.launched" ] && pass "unsafe .claude change, own-work: nothing typed" || fail "unsafe .claude change, own-work: nothing typed"

  g -C "$MAIN" worktree add -q --detach "$SCR/wt-claudrev" claude-change 2>/dev/null
  echo '{}' >"$SCR/wt-claudrev/.mcp.json"
  eq "unsafe .claude change, review: spawned after neutralize" "spawned" "$(dispatch claudrev "$SCR/wt-claudrev" "echo launched > '$SCR/claudrev.launched'")"
  wait_file "$SCR/claudrev.launched" 15 && pass "unsafe .claude change, review: invocation typed" || fail "unsafe .claude change, review: invocation typed"
  eq "neutralize: changed config back to base" '{}' "$(cat "$SCR/wt-claudrev/.claude/settings.json")"
  [ ! -e "$SCR/wt-claudrev/.mcp.json" ] && pass "neutralize: added .mcp.json removed" || fail "neutralize: added .mcp.json removed"
  has "neutralize: commit keeps the PR change" 'hooks' "$(g -C "$SCR/wt-claudrev" show HEAD:.claude/settings.json)"

  g -C "$MAIN" worktree add -q "$SCR/wt-model" -b model 2>/dev/null
  dispatch model "$SCR/wt-model" "NO_SUBAGENTS=1 printf '%s\\n' claude --x > '$SCR/model.argv'" AUTO-fixtest >/dev/null
  wait_file "$SCR/model.argv" 15
  eq "bucket_models adds --model" "claude --settings {\"awaySummaryEnabled\":false} --model sonnet --x" "$(paste -sd' ' "$SCR/model.argv" 2>/dev/null)"
  dispatch bucket "$SCR/wt-model" "echo \$AUTO_NEW_DAY_BUCKET > '$SCR/bucket.out'" AUTO-fixtest >/dev/null
  wait_file "$SCR/bucket.out" 15
  eq "bootstrap exports AUTO_NEW_DAY_BUCKET from the session name" "fixtest" "$(cat "$SCR/bucket.out" 2>/dev/null)"

  g -C "$MAIN" worktree add -q "$SCR/wt-nomodel" -b nomodel 2>/dev/null
  dispatch nomodel "$SCR/wt-nomodel" "printf '%s\\n' claude --x > '$SCR/nomodel.argv'" fixtest-dispatch >/dev/null
  wait_file "$SCR/nomodel.argv" 15
  eq "no bucket_models entry: no --model" "claude --settings {\"awaySummaryEnabled\":false} --x" "$(paste -sd' ' "$SCR/nomodel.argv" 2>/dev/null)"

  g -C "$MAIN" worktree add -q "$SCR/wt-dialog" -b dialog 2>/dev/null
  eq "safe untrusted repo: spawned" "spawned" "$(dispatch dialog "$SCR/wt-dialog" "bash '$FIX/fake-trust-dialog.sh' '$SCR/dialog.out'")"
  wait_file "$SCR/dialog.out" 20
  eq "safe untrusted repo: trust dialog answered in the pane" "accepted" "$(cat "$SCR/dialog.out" 2>/dev/null)"

  # Worker cap 1: the second worker waits in its window until the first writes done.json.
  mkdir -p "$SCR/capbin"
  ln -sf "$(command -v sleep)" "$SCR/capbin/claude"
  g -C "$MAIN" worktree add -q "$SCR/wt-cap1" -b cap1 2>/dev/null
  g -C "$MAIN" worktree add -q "$SCR/wt-cap2" -b cap2 2>/dev/null
  eq "cap 1, first worker: spawned" "spawned" "$(AUTO_NEW_DAY_MAX_WORKERS=1 dispatch cap1 "$SCR/wt-cap1" "echo go > '$SCR/cap1.launched'; '$SCR/capbin/claude' 300" fixtest-cap)"
  wait_file "$SCR/cap1.launched" 15 && pass "cap 1, first worker: launched" || fail "cap 1, first worker: launched"
  eq "cap 1, second worker: queued" "queued" "$(AUTO_NEW_DAY_MAX_WORKERS=1 dispatch cap2 "$SCR/wt-cap2" "echo go > '$SCR/cap2.launched'" fixtest-cap)"
  eq "cap 1, queued window exists: skipped" "skipped" "$(AUTO_NEW_DAY_MAX_WORKERS=1 dispatch cap2 "$SCR/wt-cap2" "echo go > '$SCR/cap2.launched'" fixtest-cap)"
  sleep 3
  [ ! -e "$SCR/cap2.launched" ] && pass "cap 1, second worker: not launched while first is busy" || fail "cap 1, second worker: not launched while first is busy"
  echo '{}' >"$DATE_DIR/dispatch/review-cap1.done.json"
  wait_file "$SCR/cap2.launched" 30 && pass "cap 1, second worker: launched after first is done" || fail "cap 1, second worker: launched after first is done"
else
  echo "skip bootstrap/dispatch cases: direnv not installed"
fi

echo "== watchdog"
WD="$SCR/wd"
mkdir -p "$WD" "$SCR/bin"
ln -s "$(command -v sleep)" "$SCR/bin/claude"

tmux new-session -d -s fixtest-wd-dialog "printf ' ❯ No, exit\n   Yes, I trust this folder\n enter to confirm · esc to cancel\n'; sleep 60"
WATCHDOG_CHECKS=1 "$SCRIPTS/window-watchdog.sh" fixtest-wd-dialog: "$WD/dialog"
has "dialog on screen: reason" 'reason: dialog or question waiting' "$(cat "$WD/dialog.blocked.md" 2>/dev/null)"
has "dialog on screen: pane lines kept" 'Yes, I trust this folder' "$(cat "$WD/dialog.blocked.md" 2>/dev/null)"

tmux new-session -d -s fixtest-wd-noclaude "sleep 60"
WATCHDOG_CHECKS=1 "$SCRIPTS/window-watchdog.sh" fixtest-wd-noclaude: "$WD/noclaude"
has "no claude process: reason" 'reason: no claude process' "$(cat "$WD/noclaude.blocked.md" 2>/dev/null)"

tmux new-session -d -s fixtest-wd-stall "echo working; '$SCR/bin/claude' 60"
WATCHDOG_CHECKS="1 2" "$SCRIPTS/window-watchdog.sh" fixtest-wd-stall: "$WD/stall"
has "unchanged pane: stalled" 'reason: stalled' "$(cat "$WD/stall.blocked.md" 2>/dev/null)"

tmux new-session -d -s fixtest-wd-busy "'$SCR/bin/claude' 60 & while :; do date +%s%N; sleep 0.3; done"
WATCHDOG_CHECKS="1 2" "$SCRIPTS/window-watchdog.sh" fixtest-wd-busy: "$WD/busy"
[ ! -e "$WD/busy.blocked.md" ] && pass "changing pane with claude: no blocked.md" || fail "changing pane with claude: no blocked.md"

tmux new-session -d -s fixtest-wd-done "sleep 60"
echo '{}' >"$WD/done.done.json"
WATCHDOG_CHECKS=1 "$SCRIPTS/window-watchdog.sh" fixtest-wd-done: "$WD/done"
[ ! -e "$WD/done.blocked.md" ] && pass "done.json present: no blocked.md" || fail "done.json present: no blocked.md"

gone_pane=$(tmux new-session -d -P -F '#{pane_id}' -s fixtest-wd-gone "sleep 60")
tmux kill-session -t fixtest-wd-gone
WATCHDOG_CHECKS=1 "$SCRIPTS/window-watchdog.sh" "$gone_pane" "$WD/gone"
has "pane gone: reason" 'reason: pane gone' "$(cat "$WD/gone.blocked.md" 2>/dev/null)"

echo
if [ "$fails" -eq 0 ]; then
  echo "dispatch_test: all passed"
  exit 0
fi
echo "dispatch_test: $fails failed"
exit 1
