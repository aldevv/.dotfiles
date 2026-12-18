#!/usr/bin/env bash
# triage.sh: dependency defer, the reviewed-locally skip, stale fallback markers,
# and unchanged existing outcomes (merged discard, force, fresh marker skip).
source "$(dirname "$0")/lib.sh"

S=$(scratch)
trap 'rm -rf "$S"' EXIT
mkdir -p "$S/state" "$S/gh"
cp -a "$FIXTURES/triage/dates" "$S/state/"
cp -a "$FIXTURES/triage/gh/pr-view" "$S/gh/"
echo '{"schemaVersion": 2, "items": {}, "reviewedPRs": {}}' >"$S/state/state.json"
export FAKE_GH_DIR="$S/gh" PATH="$FIXTURES/bin:$PATH" AUTO_NEW_DAY_STATE_DIR="$S/state"
export AUTO_NEW_DAY_APPROVERS="" AUTO_NEW_DAY_MAX_PR_AGE_DAYS=0
R="$FIXTURES/triage/relations"
triage() { "$SCRIPTS/triage.sh" --today 2026-01-15 "$@"; }
PR=https://github.com/acme/repo-a

assert_eq "inprogress with open blocker defers" "defer blocked-by ABC-1" \
  "$(triage --bucket inprogress --key ABC-5 --relations "$R/blocked.json")"
assert_eq "inprogress with parent PR open defers" "defer blocked-by ABC-0" \
  "$(triage --bucket inprogress --key ABC-5 --relations "$R/parent-open.json")"
assert_eq "resolved blockers dispatch" "dispatch" \
  "$(triage --bucket inprogress --key ABC-5 --relations "$R/resolved.json")"
assert_eq "relations ignored outside inprogress" "dispatch" \
  "$(triage --bucket inreview --key ABC-5 --relations "$R/blocked.json")"
assert_eq "--force beats a blocker" "dispatch" \
  "$(triage --bucket inprogress --key ABC-5 --relations "$R/blocked.json" --force)"
echo 'nope' >"$S/bad.json"
triage --bucket inprogress --key ABC-5 --relations "$S/bad.json" >/dev/null 2>&1
assert_eq "bad relations file exits 1" "1" "$?"

assert_eq "reviewed locally, head unchanged: skip with reason code" \
  "skip reviewed-locally no new commits since 2026-01-14 (abc12345)" \
  "$(triage --bucket inreview-others --key repo-a-7 --pr-url "$PR/pull/7")"
assert_eq "reviewed locally, head moved: dispatch" "dispatch" \
  "$(triage --bucket inreview-others --key repo-a-8 --pr-url "$PR/pull/8")"
assert_eq "merged PR still discards first" \
  "discard pr-merged PR $PR/pull/9 merged at 2026-01-14T10:00:00Z" \
  "$(triage --bucket inreview-others --key repo-a-9 --pr-url "$PR/pull/9")"

M="$S/state/markers/inprogress"
mkdir -p "$M"
touch "$M/ABC-6.md"
assert_eq "fresh fallback marker still skips" "skip marker exists at $M/ABC-6.md" \
  "$(triage --bucket inprogress --key ABC-6 | cut -d'(' -f1 | sed 's/ $//')"
touch -d "-20 days" "$M/ABC-6.md"
assert_eq "fallback marker older than 14 days is ignored" "dispatch" "$(triage --bucket inprogress --key ABC-6)"
touch -d "-5 days" "$M/ABC-6.md"
assert_eq "5-day fallback marker skips by default" "skip" "$(triage --bucket inprogress --key ABC-6 | cut -d' ' -f1)"
assert_eq "--marker-max-age-days 3 ignores it" "dispatch" "$(triage --bucket inprogress --key ABC-6 --marker-max-age-days 3)"
touch -d "-2 days" "$M/ABC-6.md"
assert_eq "fallback marker older than updatedAt is ignored" "dispatch" \
  "$(triage --bucket inprogress --key ABC-6 --updated-at "$(date -d '-1 day' -Iseconds)")"
assert_eq "marker file itself is left in place" "yes" "$([ -f "$M/ABC-6.md" ] && echo yes)"

triage --bucket inprogress --key ABC-6 --updated-at "not a date" >/dev/null 2>&1
assert_eq "bad --updated-at exits 1" "1" "$?"

D="$S/state/dates"
mkdir -p "$D/2026-01-13/dispatch" "$D/2026-01-14/dispatch"
echo '{"verdict":"no","reason":"no documented signal, no code"}' >"$D/2026-01-14/dispatch/ABC-7.done.json"
assert_eq "inprogress with a prior verdict no is dropped" \
  "drop done-no 2026-01-14: no documented signal, no code" \
  "$(triage --bucket inprogress --key ABC-7)"
assert_eq "--force re-dispatches a done-no item" "dispatch" "$(triage --bucket inprogress --key ABC-7 --force)"
assert_eq "done-no does not drop inreview-others" "dispatch" \
  "$(triage --bucket inreview-others --key ABC-7 --pr-url "$PR/pull/8")"
echo '{"verdict":"no","reason":"old"}' >"$D/2026-01-13/dispatch/ABC-8.done.json"
echo '{"verdict":"yes","reason":"newer"}' >"$D/2026-01-14/dispatch/ABC-8.done.json"
assert_eq "only the latest prior manifest counts" "dispatch" "$(triage --bucket inprogress --key ABC-8)"
mkdir -p "$D/2026-01-15/dispatch"
echo '{"verdict":"no","reason":"today"}' >"$D/2026-01-15/dispatch/ABC-9.done.json"
assert_eq "today's own manifest is not a prior drop" "dispatch" "$(triage --bucket inprogress --key ABC-9)"

finish
