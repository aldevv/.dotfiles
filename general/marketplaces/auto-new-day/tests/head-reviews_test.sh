#!/usr/bin/env bash
# head-reviews.sh: one window per unreviewed commit, a library without a PR included;
# a finished commit never repeats, a dead window is retried, bad evidence is refused.
source "$(dirname "$0")/lib.sh"

S=$(scratch)
trap 'rm -rf "$S"' EXIT
export AUTO_NEW_DAY_STATE_DIR="$S/state" HEAD_REVIEWS_TMUX_DISPATCH="$S/bin/dispatch" FAKE="$S/gh"
D="$S/state/dates/2026-01-15"
export AUTO_NEW_DAY_DATE_DIR="$D"
mkdir -p "$S/bin" "$FAKE" "$D"
export PATH="$S/bin:$PATH"
LIB=$(printf 'a%.0s' {1..40}); LIB2=$(printf 'b%.0s' {1..40}); APP=$(printf 'c%.0s' {1..40}); OTHER=$(printf 'd%.0s' {1..40})

cat >"$S/bin/gh" <<'GH'
#!/usr/bin/env bash
all="$*"
case "$all" in
  *"repos/acme/lib/commits/HEAD"*) cat "$FAKE/lib-head" ;;
  *"repos/acme/app/commits/HEAD"*) cat "$FAKE/app-head" ;;
  *"pr list -R acme/app"*) cat "$FAKE/app-prs" ;;
  *"repos/acme/app/contents/deps.txt?ref="*) cat "$FAKE/deps-${all##*ref=}" ;;
  *) echo "fake gh: $*" >&2; exit 1 ;;
esac
GH
cat >"$S/bin/dispatch" <<'TD'
#!/usr/bin/env bash
echo "$1 $2" >>"$FAKE/spawned"
cat "$FAKE/spawn-result" 2>/dev/null || echo spawned
TD
chmod +x "$S/bin/"*
echo "$LIB" >"$FAKE/lib-head"
echo "$OTHER" >"$FAKE/app-head"
jq -n --arg a "$APP" --arg o "$OTHER" '[{number: 5, url: "https://github.com/acme/app/pull/5", title: "use lib", headRefOid: $a},
  {number: 6, url: "https://github.com/acme/app/pull/6", title: "unrelated", headRefOid: $o}]' >"$FAKE/app-prs"
echo "acme/lib v1" >"$FAKE/deps-$APP"
echo "nothing" >"$FAKE/deps-$OTHER"
echo '{"working_root": "/tmp", "discovery": {"review_repos": [{"repo": "acme/lib", "dependents": [{"repo": "acme/app", "file": "deps.txt", "contains": "acme/lib"}]}]}}' >"$S/profile.json"

hr() { "$SCRIPTS/head-reviews.sh" "$@"; }
rows() { jq -r '[.[] | "\(.window // .repo):\(.status)"] | join(" ")'; }
dispatch() { hr dispatch --profile "$S/profile.json" --date-dir "$D" "$@"; }
spawned() { wc -l <"$FAKE/spawned" | tr -d ' '; }

assert_eq "plan has the library and only the PR that uses it" "app#5-cccccccc:dispatch lib-aaaaaaaa:dispatch" \
  "$(hr plan --profile "$S/profile.json" | rows)"
dispatch --dry-run >/dev/null
assert_eq "dry-run opens and claims nothing" "no no" \
  "$([ -e "$FAKE/spawned" ] && echo yes || echo no) $([ -e "$S/state/head-reviews" ] && echo yes || echo no)"
dispatch >/dev/null
assert_eq "one window each" "AUTO-head-reviews app#5-cccccccc
AUTO-head-reviews lib-aaaaaaaa" "$(sort "$FAKE/spawned")"
assert_eq "library payload names the dependent commit" "$APP" "$(jq -r '.dependents[0].sha' "$D/dispatch/review-lib-aaaaaaaa.json")"
assert_eq "create.md lists both windows" "2" "$(grep -c '^### Window: ' "$S/state/dates/2026-01-15-create.md")"
assert_eq "same day rerun is in flight" "app#5-cccccccc:in-flight lib-aaaaaaaa:in-flight" "$(dispatch | rows)"
assert_eq "rerun opened nothing" "2" "$(spawned)"

L="$S/state/head-reviews/acme/lib/$LIB.json"
echo "findings" >"$S/report.md"
checks() { jq -n --arg s "$1" --arg st "$2" '{sha: $s, checks: [{name: "test", status: $st}]}' >"$S/checks.json"; }
finish_lib() { hr done --repo acme/lib --sha "$1" --verdict "$2" --reason r --report "$3" --checks "$S/checks.json" >/dev/null 2>&1; echo $?; }
checks "$LIB" pass
assert_eq "missing report refused" "2" "$(finish_lib "$LIB" yes "$S/none.md")"
checks "$LIB2" pass
assert_eq "checks for another commit refused" "2" "$(finish_lib "$LIB" yes "$S/report.md")"
checks "$LIB" fail
assert_eq "verdict yes over a failed check refused" "2" "$(finish_lib "$LIB" yes "$S/report.md")"
assert_eq "refusals leave it claimed" "claimed" "$(jq -r .status "$L")"

age() { jq '.claimedAt = "2026-01-01T00:00:00Z"' "$L" >"$L.t" && mv "$L.t" "$L"; }
age
assert_eq "an old claim with no report is retried" "2" "$(dispatch >/dev/null; jq -r .attempts "$L")"
age; dispatch >/dev/null; age
assert_eq "stops after three attempts" "stuck" "$(hr plan --profile "$S/profile.json" | jq -r '.[] | select(.kind == "repo").status')"

checks "$LIB" pass
assert_eq "done accepted" "0" "$(finish_lib "$LIB" yes "$S/report.md")"
assert_eq "done file written for the outcomes table" "yes" "$(jq -r .verdict "$D/dispatch/review-lib-aaaaaaaa.done.json")"
before=$(spawned)
assert_eq "reviewed commit is skipped" "reviewed" "$(dispatch | jq -r '.[] | select(.kind == "repo").status')"
assert_eq "and opens nothing" "$before" "$(spawned)"

echo "$LIB2" >"$FAKE/lib-head"
assert_eq "a new commit is dispatched against the last reviewed one" "dispatch $LIB" \
  "$(hr plan --profile "$S/profile.json" | jq -r '.[] | select(.kind == "repo") | "\(.status) \(.base)"')"

echo "failed: tmux" >"$FAKE/spawn-result"
dispatch >/dev/null; rc=$?
assert_eq "failed spawn exits 3 and is not claimed" "3 no" "$rc $([ -e "$S/state/head-reviews/acme/lib/$LIB2.json" ] && echo yes || echo no)"
rm "$FAKE/deps-$APP"
out=$(hr plan --profile "$S/profile.json" 2>/dev/null); rc=$?
assert_eq "a failed lookup is an error row, not a silent skip" "3 error" "$rc $(jq -r '.[] | select(.kind == "error").status' <<<"$out")"

finish
