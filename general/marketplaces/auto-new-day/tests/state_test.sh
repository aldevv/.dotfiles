#!/usr/bin/env bash
# state.sh: migration of the legacy shapes, per-item set/get/fail/done, prune, bad input.
source "$(dirname "$0")/lib.sh"

S=$(scratch)
trap 'rm -rf "$S"' EXIT
ST="$S/state.json"
cp "$FIXTURES/state/legacy-state.json" "$ST"
state() { "$SCRIPTS/state.sh" --state "$ST" "$@"; }

state set ABC-1 '{"x": 1}' >/dev/null 2>&1
assert_eq "writes refuse an unmigrated file (exit 3)" "3" "$?"

out=$(state migrate)
assert_eq "migrate moves recent legacy entries to items" '["ABC-11","ABC-13","ABC-14"]' "$(jq -c .movedToItems <<<"$out")"
assert_eq "migrate moves closed or stale entries to done/" '["ABC-10","ABC-12"]' "$(jq -c .movedToDone <<<"$out")"
assert_eq "migrate backs up first" "1" "$(ls "$S" | grep -c '^state.json.bak.')"
assert_eq "migrated shape" \
  '{"schemaVersion":2,"keys":["items","lastSweepAt","reviewedPRs","schemaVersion"],"items":["ABC-11","ABC-13","ABC-14"]}' \
  "$(jq -c '{schemaVersion, keys: keys, items: (.items | keys)}' "$ST")"
assert_eq "items entry wins over tickets entry" "2099-01-02T00:00:00Z|/w/repo-y/.inprogress/ABC-14.md" \
  "$(jq -r '.items["ABC-14"] | "\(.lastCheckedAt)|\(.markerPath)"' "$ST")"
assert_eq "tickets entry wins over top-level entry" "left-active-status|migrated-stale" \
  "$(jq -r '"\(.state)|\(.outcome)"' "$S/done/ABC-12.json")"
assert_eq "string reviewedPRs values become objects" '{"reviewedAt":"2020-01-01T00:00:00Z"}' \
  "$(jq -c '.reviewedPRs["https://github.com/acme/repo-a/pull/1"]' "$ST")"
assert_eq "migrate is idempotent" "false" "$(state migrate | jq -r .migrated)"

state set ABC-20 '{"bucket": "inreview", "dispatch": {"window": "w1"}}'
state set ABC-20 '{"dispatch": {"status": "running"}}'
assert_eq "set deep-merges" '{"bucket":"inreview","dispatch":{"window":"w1","status":"running"}}' "$(state get ABC-20 | jq -c .)"
assert_eq "get absent key is null" "null" "$(state get ABC-99)"
assert_eq "fail counts attempts" "1 2" "$(state fail ABC-20 'window gone') $(state fail ABC-20 'window gone')"
assert_eq "URL keys live in reviewedPRs" "1" \
  "$(state fail https://github.com/acme/repo-b/pull/5 'idle' >/dev/null; jq '.reviewedPRs["https://github.com/acme/repo-b/pull/5"].dispatch.attempts' "$ST")"
done_file=$(state done ABC-20 --outcome merged --note "shipped")
assert_eq "done writes done/<key>.json and drops the entry" "merged|shipped|failed|null" \
  "$(jq -r '"\(.outcome)|\(.note)|\(.dispatch.status)"' "$done_file")|$(state get ABC-20)"
assert_eq "done file name for a PR URL" "$S/done/pr-acme-repo-b-5.json" \
  "$(state done https://github.com/acme/repo-b/pull/5)"

assert_eq "prune drops only old closed reviews" '["https://github.com/acme/repo-a/pull/2"]' \
  "$(state prune --days 30 | jq -c .pruned)"
assert_eq "prune keeps open, recent and unknown" '["https://github.com/acme/repo-a/pull/1","https://github.com/acme/repo-a/pull/3","https://github.com/acme/repo-a/pull/4"]' \
  "$(jq -c '.reviewedPRs | keys' "$ST")"

state set ABC-1 'not json' >/dev/null 2>&1
assert_eq "set rejects non-JSON (exit 2)" "2" "$?"
state set ABC-1 '[1]' >/dev/null 2>&1
assert_eq "set rejects non-object (exit 2)" "2" "$?"
state bogus >/dev/null 2>&1
assert_eq "unknown command exits 2" "2" "$?"

finish
