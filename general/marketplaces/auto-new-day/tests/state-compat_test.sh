#!/usr/bin/env bash
# state-write.sh / mark_done.sh / reset-ticket.sh on both the legacy layout (.tickets,
# top-level keys) and schemaVersion 2 (.items); legacy-cleanup.sh; run-sweep.sh's
# migrate + cleanup pre-step. Scratch state dirs only.
source "$(dirname "$0")/lib.sh"

S=$(scratch)
trap 'rm -rf "$S"' EXIT
LEGACY='{"lastSweepAt":"2099-01-01T00:00:00Z","ABC-1":{"lastCheckedAt":"2099-01-01T00:00:00Z"},
  "tickets":{"ABC-2":{"lastCheckedAt":"2099-01-01T00:00:00Z"}},
  "reviewedPRs":{"https://github.com/acme/r/pull/3":{"reviewedAt":"2099-01-01T00:00:00Z"}}}'
V2='{"schemaVersion":2,"items":{"ABC-1":{"lastCheckedAt":"old"},"ABC-2":{"x":1}},
  "reviewedPRs":{"https://github.com/acme/r/pull/3":{"reviewedAt":"2099-01-01T00:00:00Z"}}}'
# $1=name, $2=json; prints the state dir
mkstate() { mkdir -p "$S/$1" && jq . <<<"$2" >"$S/$1/state.json" && echo "$S/$1"; }
md() { HOME="$S/home" AUTO_NEW_DAY_STATE_DIR="$1" "$SCRIPTS/mark_done.sh" --state-json "$1/state.json" --dates-dir "$1/dates" "${@:2}" 2>/dev/null; }

echo "== state-write.sh"
d=$(mkstate sw-v2 "$V2")
jq '. + {"ABC-1": {"lastCheckedAt": "new"}} | .tickets = {"ABC-3": {"y": 1}} | del(.schemaVersion)' "$d/state.json" \
  | "$SCRIPTS/state-write.sh" "$d/state.json"
assert_eq "legacy write onto schema 2 folds into .items (fresh value wins)" \
  '{"keys":["items","reviewedPRs","schemaVersion"],"items":{"ABC-1":{"lastCheckedAt":"new"},"ABC-2":{"x":1},"ABC-3":{"y":1}}}' \
  "$(jq -c '{keys: keys, items}' "$d/state.json")"
d=$(mkstate sw-legacy "$LEGACY")
jq '.tickets["ABC-4"] = {}' "$d/state.json" | "$SCRIPTS/state-write.sh" "$d/state.json"
assert_eq "legacy write onto legacy stays legacy" '["ABC-1","lastSweepAt","reviewedPRs","tickets"]' "$(jq -c keys "$d/state.json")"

echo "== mark_done.sh"
d=$(mkstate md-legacy "$LEGACY")
md "$d" --bucket inprogress --key ABC-2 >/dev/null
md "$d" --bucket inreview --key ABC-1 >/dev/null
md "$d" --bucket inreview-others --key repo-3 --pr-url https://github.com/acme/r/pull/3 >/dev/null
assert_eq "legacy: tickets, top-level and reviewedPRs entries removed" '{"lastSweepAt":"2099-01-01T00:00:00Z","tickets":{},"reviewedPRs":{}}' "$(jq -c . "$d/state.json")"
d=$(mkstate md-v2 "$V2")
out=$(md "$d" --bucket inreview --key ABC-1 --outcome pushed --reason "operator pushed")
assert_eq "v2: removed_state=1" yes "$(grep -q 'removed_state=1' <<<"$out" && echo yes || echo no)"
assert_eq "v2: entry archived to done/ with outcome and note" "pushed|operator pushed|old" \
  "$(jq -r '"\(.outcome)|\(.note)|\(.lastCheckedAt)"' "$d/done/ABC-1.json")"
md "$d" --bucket inreview-others --key repo-3 --pr-url https://github.com/acme/r/pull/3 >/dev/null
assert_eq "v2: items and reviewedPRs left" '{"schemaVersion":2,"items":{"ABC-2":{"x":1}},"reviewedPRs":{}}' "$(jq -c . "$d/state.json")"
out=$(md "$d" --bucket inprogress --key ABC-99)
assert_eq "v2: absent key is a clean miss" yes "$(grep -q 'removed_state=0' <<<"$out" && [ ! -e "$d/done/ABC-99.json" ] && echo yes || echo no)"

echo "== reset-ticket.sh"
for kind in legacy v2; do
  if [ "$kind" = legacy ]; then d=$(mkstate rt-legacy "$LEGACY"); else d=$(mkstate rt-v2 "$V2"); fi
  mkdir -p "$d/work"
  AUTO_NEW_DAY_STATE_DIR="$d" AUTO_NEW_DAY_WORKING_ROOT="$d/work" "$SCRIPTS/reset-ticket.sh" --dry-run ABC-2 >/dev/null
  assert_eq "$kind: dry run leaves ABC-2" 1 "$(jq '[.. | objects | has("ABC-2")] | map(select(.)) | length' "$d/state.json")"
  AUTO_NEW_DAY_STATE_DIR="$d" AUTO_NEW_DAY_WORKING_ROOT="$d/work" "$SCRIPTS/reset-ticket.sh" ABC-2 >/dev/null
  AUTO_NEW_DAY_STATE_DIR="$d" AUTO_NEW_DAY_WORKING_ROOT="$d/work" "$SCRIPTS/reset-ticket.sh" ABC-1 >/dev/null
  assert_eq "$kind: ABC-1 and ABC-2 gone" 0 "$(jq '[.. | objects | (has("ABC-1") or has("ABC-2"))] | map(select(.)) | length' "$d/state.json")"
done
assert_eq "v2 stays schema 2" 2 "$(jq .schemaVersion "$S/rt-v2/state.json")"

echo "== legacy-cleanup.sh"
L="$S/lc"
mkdir -p "$L/guards/ABC-1/bin" "$L/guards/ABC-2" "$L/guards/own-work/bin" "$L/guards/review" "$L/guards-reviews/repo-1" \
  "$L/dispatch" "$L/dates/2026-01-08/dispatch" "$L/backups"
echo x >"$L/dispatch/ABC-1.json"
echo x >"$L/dates/2026-01-08/dispatch/ABC-2.json"
: >"$L/sweep.log"
echo x >"$L/state.json.bak.2025-12-01"
echo x >"$L/state.json.bak.20260110T060000"
echo x >"$L/dates/2025-12-01-create.md.bak-prenames"
echo x >"$L/backups/state.json.bak.old"
touch -d '2025-12-01' "$L/state.json.bak.2025-12-01" "$L/dates/2025-12-01-create.md.bak-prenames" "$L/backups/state.json.bak.old"
out=$("$SCRIPTS/legacy-cleanup.sh" --state-dir "$L" --today 2026-01-10 --dry-run)
assert_eq "dry run moves nothing" "no" "$([ -e "$L/attic" ] && echo yes || echo no)"
out=$("$SCRIPTS/legacy-cleanup.sh" --state-dir "$L" --today 2026-01-10)
assert_eq "moves the dead legacy paths only" \
  '["guards/ABC-1","guards-reviews","dispatch","sweep.log","dates/2025-12-01-create.md.bak-prenames","state.json.bak.2025-12-01"]' \
  "$(jq -c .moved <<<"$out")"
assert_eq "moved into attic/<today>, kept the rest" "yes" \
  "$([ -d "$L/attic/2026-01-10/guards/ABC-1/bin" ] && [ -f "$L/attic/2026-01-10/dispatch/ABC-1.json" ] && [ -d "$L/guards/ABC-2" ] \
     && [ -d "$L/guards/own-work" ] && [ -f "$L/state.json.bak.20260110T060000" ] && [ -f "$L/backups/state.json.bak.old" ] && echo yes || echo no)"
before=$(find "$L" | sort | md5sum)
assert_eq "second run is a no-op" '[]' "$("$SCRIPTS/legacy-cleanup.sh" --state-dir "$L" --today 2026-01-10 | jq -c .moved)"
assert_eq "second run changes nothing on disk" "$before" "$(find "$L" | sort | md5sum)"

echo "== run-sweep.sh pre-step"
FIX="$TESTS_DIR/fixtures/run-sweep"
R="$S/rs"
mkdir -p "$R/state/guards/ABC-7" "$R/claude-config"
jq . <<<"$LEGACY" >"$R/state/state.json"
DAY=$(date +%F)
(
  cd "$R" || exit 1
  PATH="$FIX/bin:$PATH" SHELL=/bin/true CLAUDE_CONFIG_DIR="$R/claude-config" AUTO_NEW_DAY_STATE_DIR="$R/state" \
    AUTO_NEW_DAY_PROFILE="$FIX/profile.json" AUTO_NEW_DAY_NOTIFY_CMD=true FAKE_CLAUDE_MODE=ok \
    FAKE_CLAUDE_LOG="$R/claude.log" FAKE_REPORT="$R/state/dates/$DAY-report.md" \
    timeout 20 "$TESTS_DIR/../scripts/run-sweep.sh" --session-id 11111111-2222-3333-4444-555555555555 \
    --status-file "$R/status.json" -- /fake:new-day >"$R/out" 2>&1
)
assert_eq "sweep ran" true "$(jq .ok "$R/status.json" 2>/dev/null)"
assert_eq "state migrated to schema 2 before claude" '2|["ABC-1","ABC-2"]' "$(jq -c '"\(.schemaVersion)|\(.items | keys)"' -r "$R/state/state.json")"
assert_eq "legacy guard dir moved to the attic" yes "$([ -d "$R/state/attic/$DAY/guards/ABC-7" ] && echo yes || echo no)"

finish
