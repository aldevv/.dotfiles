#!/usr/bin/env bash
# stop-no-operator-questions.py (block + blocked.md record) and session-context.py
# (per-bucket context files), fed synthetic hook payloads.
source "$(dirname "$0")/lib.sh"

S=$(scratch)
trap 'rm -rf "$S"' EXIT
STOP="$SCRIPTS/stop-no-operator-questions.py"
CTX="$SCRIPTS/session-context.py"
DD="$S/dates/2026-01-02"
mkdir -p "$DD/dispatch"

# $1=first user prompt, $2=assistant reply; writes a transcript and prints its path
transcript() {
  local t="$S/t.$RANDOM.jsonl"
  jq -nc --arg u "$1" '{type: "user", message: {content: $u}}' >"$t"
  jq -nc --arg a "$2" '{type: "assistant", message: {content: [{type: "text", text: $a}]}}' >>"$t"
  echo "$t"
}
# $1=transcript, $2=stop_hook_active; rest=env
stop() {
  local t=$1 active=$2
  shift 2
  jq -nc --arg t "$t" --argjson a "$active" '{transcript_path: $t, stop_hook_active: $a}' | env -u AUTO_NEW_DAY_ITEM_PREFIX "$@" "$STOP"
}

ASK="I fixed the test. Should I push the branch now? The rest is done."
slash=$(transcript "<command-name>/fake:fix-bug</command-name> ABC-1" "$ASK")

out=$(stop "$slash" false AUTO_NEW_DAY_DATE_DIR="$DD" AUTO_NEW_DAY_TICKET=ABC-1)
assert_eq "question after a slash prompt is blocked" block "$(jq -r .decision <<<"$out")"
assert_eq "blocked question lands in <ticket>.blocked.md" "question: Should I push the branch now?" \
  "$(grep '^question:' "$DD/dispatch/ABC-1.blocked.md")"
assert_eq "record has no reason: line (does not stop a relaunch)" 0 "$(grep -c '^reason:' "$DD/dispatch/ABC-1.blocked.md")"

out=$(stop "$slash" true AUTO_NEW_DAY_DATE_DIR="$DD" AUTO_NEW_DAY_TICKET=ABC-1)
assert_eq "second attempt is let through" "" "$out"
assert_eq "second attempt is recorded too" 1 "$(grep -c 'let through' "$DD/dispatch/ABC-1.blocked.md")"

stop "$slash" false AUTO_NEW_DAY_DATE_DIR="$DD" AUTO_NEW_DAY_WINDOW='repo#7' >/dev/null
assert_eq "review window record goes to review-<window>.blocked.md" 1 "$(grep -c '^question:' "$DD/dispatch/review-repo#7.blocked.md")"

stop "$slash" false AUTO_NEW_DAY_DATE_DIR="$DD" AUTO_NEW_DAY_ITEM_PREFIX="$DD/dispatch/inreview-ABC-9" >/dev/null
assert_eq "AUTO_NEW_DAY_ITEM_PREFIX wins" 1 "$(grep -c '^question:' "$DD/dispatch/inreview-ABC-9.blocked.md" 2>/dev/null || echo 0)"

typed=$(transcript "what is left on this PR" "$ASK")
assert_eq "operator-typed prompt: no block" "" "$(stop "$typed" false AUTO_NEW_DAY_DATE_DIR="$DD" AUTO_NEW_DAY_TICKET=ABC-2)"
assert_eq "operator-typed prompt: no record" no "$([ -e "$DD/dispatch/ABC-2.blocked.md" ] && echo yes || echo no)"
quiet=$(transcript "/fake:fix-bug ABC-3" "Pushed nothing. Done.")
assert_eq "no question: no block" "" "$(stop "$quiet" false AUTO_NEW_DAY_DATE_DIR="$DD" AUTO_NEW_DAY_TICKET=ABC-3)"
assert_eq "outside an AUTO window: no block" "" "$(stop "$slash" false AUTO_NEW_DAY_DATE_DIR= AUTO_NEW_DAY_TICKET=ABC-4)"

echo "review examples" >"$S/review.md"
echo "flat list" >"$S/flat.md"
jq -n --arg r "$S/review.md" --arg f "$S/flat.md" \
  '{session_context_files: [$f], session_context_files_by_bucket: {inreview: [$r]}}' >"$S/profile.json"
ctx() { env AUTO_NEW_DAY_DATE_DIR="$DD" AUTO_NEW_DAY_PROFILE="$S/profile.json" "$@" "$CTX" 0 | jq -r '.hookSpecificOutput.additionalContext // empty'; }
assert_eq "bucket in the map gets its own files" yes "$(ctx AUTO_NEW_DAY_BUCKET=inreview | grep -q 'review examples' && echo yes || echo no)"
assert_eq "bucket missing from the map gets nothing" "" "$(ctx AUTO_NEW_DAY_BUCKET=inprogress)"
assert_eq "no bucket falls back to the flat list" yes "$(ctx AUTO_NEW_DAY_BUCKET= | grep -q 'flat list' && echo yes || echo no)"
jq 'del(.session_context_files_by_bucket)' "$S/profile.json" >"$S/p2" && mv "$S/p2" "$S/profile.json"
assert_eq "profile without the map uses the flat list" yes "$(ctx AUTO_NEW_DAY_BUCKET=inprogress | grep -q 'flat list' && echo yes || echo no)"

finish
