#!/usr/bin/env bash
# dispatch-items.sh, day-status.sh and reconcile.sh against a fixed date dir:
# one item per state (done, blocked, in-flight, stalled, lost, status).
source "$(dirname "$0")/lib.sh"

S=$(scratch)
trap 'rm -rf "$S"' EXIT
cp -a "$FIXTURES/day/dates" "$S/"
DD="$S/dates/2026-01-15"
NOW=$(date -d 2026-01-15T12:00:00Z +%s)
WIN="$FIXTURES/day/windows.txt"
at() { touch -d "2026-01-15T$1Z" "${@:2}"; }
at 08:00:00 "$DD"/dispatch/*.json "$DD"/dispatch/*.md
at 09:00:00 "$DD/dispatch/ABC-2.blocked.md"
at 08:29:00 "$DD/logs/ABC-1-repo-x-11.log"
at 11:55:00 "$DD/logs/repo-a-7.log"
at 11:15:00 "$DD/logs/repo-b-8.log"
at 10:00:00 "$DD/logs/repo-c-9.log"
printf '{"schemaVersion": 2, "items": {}, "reviewedPRs": {}}\n' >"$S/state.json"

states=$("$SCRIPTS/dispatch-items.sh" --date-dir "$DD" --now "$NOW" --windows-file "$WIN" \
  | jq -c '[.[] | {item, window, alive, idleMin}]')
assert_eq "items: windows, liveness, idle" \
  '[{"item":"ABC-1","window":"ABC-1-repo-x#11","alive":false,"idleMin":211},{"item":"ABC-2","window":"ABC-2-repo-y","alive":false,"idleMin":null},{"item":"followup-ABC-3","window":null,"alive":null,"idleMin":null},{"item":"review-repo-a-7","window":"repo-a#7","alive":true,"idleMin":5},{"item":"review-repo-b-8","window":"repo-b#8","alive":true,"idleMin":45},{"item":"review-repo-c-9","window":"repo-c#9","alive":false,"idleMin":120}]' \
  "$states"

line=$("$SCRIPTS/day-status.sh" --date-dir "$DD" --now "$NOW" --windows-file "$WIN")
assert_eq "day-status count line" \
  "2026-01-15: 6 items, done 1, blocked 1, failed 0, in-flight 1, stalled 1, lost 1, status 1" "$line"
assert_golden "day-status outcomes.md" "$FIXTURES/day/expected-outcomes.md" "$S/dates/2026-01-15-outcomes.md"

out=$("$SCRIPTS/reconcile.sh" --date-dir "$DD" --now "$NOW" --windows-file "$WIN" | jq -c .)
assert_eq "reconcile summary" \
  '{"date":"2026-01-15","workers":5,"newlyFailed":["review-repo-b-8","review-repo-c-9"],"metricsAppended":4}' "$out"
assert_golden "reconcile metrics rows" "$FIXTURES/day/expected-metrics.jsonl" "$S/metrics/2026-01.jsonl"
assert_eq "failed.json reason (idle)" "log idle 45 min, no done or blocked file" \
  "$(jq -r .reason "$DD/dispatch/review-repo-b-8.failed.json")"
assert_eq "failed.json reason (gone)" "window gone, no done or blocked file" \
  "$(jq -r .reason "$DD/dispatch/review-repo-c-9.failed.json")"
assert_eq "failed.json log tail is readable" "Do you trust this folder?" \
  "$(jq -r '.lastLogLines[1] | sub("^ +"; "")' "$DD/dispatch/review-repo-b-8.failed.json")"
assert_eq "attempts recorded in state" "1 1" \
  "$(jq -r '[.reviewedPRs[].dispatch.attempts] | map(tostring) | join(" ")' "$S/state.json")"

out=$("$SCRIPTS/reconcile.sh" --date-dir "$DD" --now "$NOW" --windows-file "$WIN" | jq -c '[.newlyFailed, .metricsAppended]')
assert_eq "reconcile is idempotent" '[[],0]' "$out"
assert_eq "no duplicate metrics rows" "4" "$(wc -l <"$S/metrics/2026-01.jsonl" | tr -d ' ')"

line=$("$SCRIPTS/day-status.sh" --date-dir "$DD" --now "$NOW" --windows-file "$WIN" --out -  | tail -1)
assert_eq "day-status after reconcile" \
  "2026-01-15: 6 items, done 1, blocked 1, failed 2, in-flight 1, stalled 0, lost 0, status 1" "$line"

"$SCRIPTS/day-status.sh" --date-dir "$S/nope" >/dev/null 2>&1
assert_eq "day-status bad date dir exits non-zero" "1" "$([ $? -ne 0 ] && echo 1)"
"$SCRIPTS/reconcile.sh" --date-dir "$DD" --idle-min x >/dev/null 2>&1
assert_eq "reconcile bad --idle-min exits 2" "2" "$?"

finish
