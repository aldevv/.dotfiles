#!/usr/bin/env bash
# discover.sh writes raw gh JSON files (identity failure is fatal, later failures
# are logged); pr-union.sh recovers open PRs the search missed.
source "$(dirname "$0")/lib.sh"

S=$(scratch)
trap 'rm -rf "$S"' EXIT
cp -a "$FIXTURES/discovery/gh" "$S/gh"
export FAKE_GH_DIR="$S/gh" PATH="$FIXTURES/bin:$PATH"
mkdir -p "$S/dates/2026-01-15"

out=$("$SCRIPTS/discover.sh" --date-dir "$S/dates/2026-01-15" --details | jq -c 'del(.dir)')
assert_eq "discover summary (repo-c view missing -> 1 logged error)" \
  '{"me":"me-bot","myPrs":1,"reviewRequested":2,"details":2,"errors":1}' "$out"
assert_eq "discover files" "acme-repo-a-1.json acme-repo-b-2.json" \
  "$(ls "$S/dates/2026-01-15/discovery/pr" | xargs)"
assert_eq "failed call logged" "1" "$(grep -c 'failed: gh pr view https://github.com/acme/repo-c/pull/3' "$S/dates/2026-01-15/discovery/errors.log")"
mv "$S/gh/user.json" "$S/gh/user.json.off"
"$SCRIPTS/discover.sh" --date-dir "$S/dates/2026-01-15" >/dev/null 2>&1
assert_eq "identity failure exits 3" "3" "$?"
mv "$S/gh/user.json.off" "$S/gh/user.json"

echo '["https://github.com/acme/repo-x/pull/8"]' >"$S/known.json"
out=$("$SCRIPTS/pr-union.sh" --search "$S/gh/search-author.json" --state "$FIXTURES/discovery/state.json" --known "$S/known.json")
assert_eq "pr-union adds the open PR the search missed" \
  '["https://github.com/acme/repo-a/pull/1","https://github.com/acme/repo-x/pull/5"]' "$(jq -c '[.prs[].url]' <<<"$out")"
assert_eq "pr-union flags it" "search lag, recovered" "$(jq -r '.prs[1].recovered' <<<"$out")"
assert_eq "pr-union reports closed and unresolved" \
  '{"closed":[{"url":"https://github.com/acme/repo-x/pull/6","state":"MERGED"}],"unresolved":["https://github.com/acme/repo-x/pull/7","https://github.com/acme/repo-x/pull/8"]}' \
  "$(jq -c '{closed, unresolved}' <<<"$out")"
"$SCRIPTS/pr-union.sh" --search "$S/known.json.nope" >/dev/null 2>&1
assert_eq "pr-union bad search file exits 2" "2" "$?"

finish
