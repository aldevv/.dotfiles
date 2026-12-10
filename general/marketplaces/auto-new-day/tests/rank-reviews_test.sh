#!/usr/bin/env bash
# rank-reviews.sh: priority repo first, then re-request/mention, age, recency;
# one slot kept for the oldest unreviewed PR; the rest is backlog.
source "$(dirname "$0")/lib.sh"

S=$(scratch)
trap 'rm -rf "$S"' EXIT
rank() { "$SCRIPTS/rank-reviews.sh" --profile "$FIXTURES/rank/profile.json" --now 2026-01-15T12:00:00Z "$@"; }

rank "$FIXTURES/rank/prs.json" | jq -c '{selected: [.selected[] | {url, rank, why}], backlog: [.backlog[] | {url, ageDays}]}' >"$S/got.json"
assert_golden "ranked + capped output" "$FIXTURES/rank/expected.json" "$S/got.json"
assert_eq "--cap overrides profile, cap 1 keeps no reserve slot" '["https://github.com/acme/repo-top/pull/4"]' \
  "$(rank --cap 1 "$FIXTURES/rank/prs.json" | jq -c '[.selected[].url]')"
assert_eq "cap 0 selects nothing" "0 7" "$(rank --cap 0 "$FIXTURES/rank/prs.json" | jq -r '"\(.selected | length) \(.backlog | length)"')"
assert_eq "reads stdin" "4" "$(rank - <"$FIXTURES/rank/prs.json" | jq '.selected | length')"
echo '{"not":"a list"}' | rank - >/dev/null 2>&1
assert_eq "bad input exits 2" "2" "$?"

finish
