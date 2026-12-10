#!/usr/bin/env bash
# rtm-window.sh: what it hands tmux-dispatch.sh (bootstrap env, bucket model, item
# stem, approval wait note) and when it skips the launch. Uses a scratch copy of
# scripts/ with tmux-dispatch.sh stubbed, on a private tmux server.
source "$(dirname "$0")/lib.sh"

S=$(scratch)
export TMUX_TMPDIR="$S/tmux"
mkdir -p "$TMUX_TMPDIR"
unset TMUX TMUX_PANE AUTO_NEW_DAY_DATE_DIR
trap 'tmux kill-server 2>/dev/null; rm -rf "$S"' EXIT

cp -a "$SCRIPTS" "$S/scripts"
cat >"$S/scripts/tmux-dispatch.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$@" >"$RTM_TEST_OUT/$2.args"
if tmux has-session -t "=$1" 2>/dev/null; then tmux new-window -t "=$1:" -n "$2" -c "$3" "sleep 60"
else tmux new-session -d -s "$1" -n "$2" -c "$3" "sleep 60"; fi
echo spawned
EOF
printf '#!/bin/sh\nexit 0\n' >"$S/scripts/pr-age-tag.sh"
export RTM_TEST_OUT="$S/out"
mkdir -p "$RTM_TEST_OUT" "$S/repo"
export AUTO_NEW_DAY_STATE_DIR="$S/state" AUTO_NEW_DAY_PROFILE="$S/profile.json"
echo '{"bucket_models": {"status": "sonnet", "ready-to-merge": "haiku"}}' >"$AUTO_NEW_DAY_PROFILE"
D="$S/state/dates/2026-01-02/dispatch"
mkdir -p "$D"
echo "# body" >"$D/inreview-ABC-1.body.md"
echo "# body" >"$D/followup-ABC-2.body.md"
echo "- repo#1" >"$S/state/dates/2026-01-02/approved.md"
rtm() { "$S/scripts/rtm-window.sh" "$@" 2>&1; }
line() { sed -n "${2}p" "$RTM_TEST_OUT/$1.args"; }

out=$(rtm --session fixtest-rtm --window 'ABC-1-repo#1' --repo-dir "$S/repo" --branch feat --status inreview --body-file "$D/inreview-ABC-1.body.md")
assert_eq "inreview spawns" "rtm-window: inreview fixtest-rtm:ABC-1-repo#1" "$out"
boot=$(line 'ABC-1-repo#1' 4)
inv=$(line 'ABC-1-repo#1' 5)
case "$boot" in
  *"export AUTO_NEW_DAY_STATE_DIR='$S/state'; export AUTO_NEW_DAY_PROFILE='$S/profile.json'; cd '$S/repo'; git checkout 'feat'"*"bootstrap-window.sh' --date-dir '$S/state/dates/2026-01-02' --profile review --repo-dir '$S/repo' --bucket 'status' --item-prefix '$D/inreview-ABC-1' --final-cwd '$S/repo'") r=ok ;;
  *) r="$boot" ;;
esac
assert_eq "inreview bootstrap: env, checkout, bucket status, item stem from the body file" ok "$r"
assert_eq "inreview uses bucket_models.status" "claude --dangerously-skip-permissions --model sonnet" "$(cut -d' ' -f1-4 <<<"$inv")"
case "$inv" in *" '/auto-new-day:inreview --window ABC-1-repo#1 --body-file $D/inreview-ABC-1.body.md'") r=ok ;; *) r="$inv" ;; esac
assert_eq "inreview runs the inreview flow with window and body file" ok "$r"
assert_eq "inreview window has claude, pager panes" 2 "$(tmux list-panes -t '=fixtest-rtm:=ABC-1-repo#1' | wc -l)"

rtm --session fixtest-rtm --window 'ABC-2-repo' --repo-dir "$S/repo" --status followup --body-file "$D/followup-ABC-2.body.md" >/dev/null
assert_eq "followup without a bucket model gets none" "claude --dangerously-skip-permissions --settings" "$(line ABC-2-repo 5 | cut -d' ' -f1-3)"
echo "| Status |" >"$D/followup-ABC-2.status.md"
rtm --session fixtest-rtm --window 'ABC-2-repo' --repo-dir "$S/repo" --status followup --body-file "$D/followup-ABC-2.body.md" >/dev/null
case "$(line ABC-2-repo 5)" in *" '/auto-new-day:inprogress --window ABC-2-repo --body-file $D/followup-ABC-2.body.md --status-file $D/followup-ABC-2.status.md'") r=ok ;; *) r="$(line ABC-2-repo 5)" ;; esac
assert_eq "followup runs the inprogress flow, passes the status sidecar" ok "$r"
case "$(line ABC-2-repo 4)" in *"--bucket 'followup' --item-prefix '$D/followup-ABC-2'"*) r=ok ;; *) r=bad ;; esac
assert_eq "followup bucket key and stem" ok "$r"

rtm --session fixtest-rtm-merge --window ready-to-merge --repo-dir "$S/repo" --status skill --skill /fake-prs \
  --body-file "$S/state/dates/2026-01-02/approved.md" --out-dir "$S/state/dates/2026-01-02" >/dev/null
inv=$(line ready-to-merge 5)
case "$inv" in
  "claude --dangerously-skip-permissions --model haiku "*"'/auto-new-day:ready-to-merge /fake-prs'") r=ok ;;
  *) r="$inv" ;;
esac
assert_eq "skill window: ready-to-merge model, runs the ready-to-merge flow with the skill" ok "$r"
case "$(line ready-to-merge 4)" in
  *"--date-dir '$S/state/dates/2026-01-02' --profile review --bucket 'ready-to-merge' --item-prefix '$D/ready-to-merge'"*) r=ok ;;
  *) r=bad ;;
esac
assert_eq "skill window: no --repo-dir (working root), ready-to-merge stem" ok "$r"

printf '# operator question blocked\n\nquestion: should I push\n' >"$D/followup-ABC-2.blocked.md"
rm -f "$RTM_TEST_OUT/ABC-2-repo.args"
rtm --session fixtest-rtm --window 'ABC-2-repo' --repo-dir "$S/repo" --status followup --body-file "$D/followup-ABC-2.body.md" >/dev/null
assert_eq "a question-only blocked.md does not stop the launch" yes "$([ -f "$RTM_TEST_OUT/ABC-2-repo.args" ] && echo yes || echo no)"

printf '# watchdog blocked\n\nreason: stalled\n' >"$D/inreview-ABC-1.blocked.md"
rm -f "$RTM_TEST_OUT/ABC-1-repo#1.args"
out=$(rtm --session fixtest-rtm --window 'ABC-1-repo#1' --repo-dir "$S/repo" --status inreview --body-file "$D/inreview-ABC-1.body.md")
assert_eq "blocked.md with a reason: no launch" no "$([ -f "$RTM_TEST_OUT/ABC-1-repo#1.args" ] && echo yes || echo no)"
assert_eq "blocked.md with a reason: says so" "rtm-window: inreview fixtest-rtm:ABC-1-repo#1 (blocked: $D/inreview-ABC-1.blocked.md)" "$out"
assert_eq "blocked window still opens with its pager" 2 "$(tmux list-panes -t '=fixtest-rtm:=ABC-1-repo#1' | wc -l)"

rtm --session fixtest-rtm-park --window park --repo-dir "$S/repo" --status parked --body-file "$D/followup-ABC-2.body.md" >/dev/null
assert_eq "parked launches no claude" no "$([ -f "$RTM_TEST_OUT/park.args" ] && echo yes || echo no)"

finish
