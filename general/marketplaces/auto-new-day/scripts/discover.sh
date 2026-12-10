#!/usr/bin/env bash
# discover.sh: GitHub side of discovery as raw JSON files, so the model reads
# files instead of composing gh calls. Linear stays MCP-driven.
#
# Usage: discover.sh --date-dir <dir> [--owner <org>]... [--limit 200] [--details]
#   Writes <date-dir>/discovery/:
#     me.json                {login}
#     my-prs.json            my open PRs (gh search prs --author @me)
#     review-requested.json  open PRs requesting my review
#     pr/<owner>-<repo>-<n>.json   with --details: gh pr view per PR above
#     errors.log             one line per failed call after the first
#   The identity call is fatal (exit 3); every later call logs and continues.
#   gh output only goes through gh's own --jq, never a raw pipe into jq.
#   Prints a JSON summary.
set -euo pipefail

usage() { sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "discover.sh: $1" >&2; exit "${2:-2}"; }

DATE_DIR=""
OWNERS=()
LIMIT=200
DETAILS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --date-dir) DATE_DIR="${2:-}"; shift 2 ;;
    --owner)    OWNERS+=(--owner "${2:-}"); shift 2 ;;
    --limit)    LIMIT="${2:-}"; shift 2 ;;
    --details)  DETAILS=1; shift ;;
    -h|--help)  usage; exit 0 ;;
    *) die "unknown arg: $1" ;;
  esac
done
[ -n "$DATE_DIR" ] || die "--date-dir is required"
[ -d "$DATE_DIR" ] || die "no date dir: $DATE_DIR"
[[ "$LIMIT" =~ ^[0-9]+$ ]] || die "--limit must be a number"
OUT="$DATE_DIR/discovery"
mkdir -p "$OUT/pr"
ERRORS="$OUT/errors.log"
: >"$ERRORS"
errors=0

fetch() {
  local dest="$1"; shift
  local tmp="$dest.partial"
  if gh "$@" >"$tmp" 2>>"$ERRORS" && jq -e . "$tmp" >/dev/null 2>&1; then
    mv -f "$tmp" "$dest"
    return 0
  fi
  rm -f "$tmp"
  echo "$(date -Iseconds) failed: gh $*" >>"$ERRORS"
  errors=$((errors + 1))
  return 1
}

fetch "$OUT/me.json" api user --jq '{login: .login}' || die "identity call failed, see $ERRORS" 3

SEARCH_FIELDS=url,number,title,repository,author,createdAt,updatedAt,isDraft,labels
fetch "$OUT/my-prs.json" search prs --author @me --state open --limit "$LIMIT" "${OWNERS[@]}" \
  --json "$SEARCH_FIELDS" --jq '.' || true
fetch "$OUT/review-requested.json" search prs --review-requested @me --state open --limit "$LIMIT" "${OWNERS[@]}" \
  --json "$SEARCH_FIELDS" --jq '.' || true

details=0
if [ "$DETAILS" = 1 ]; then
  VIEW_FIELDS=url,number,state,author,headRefName,headRefOid,baseRefName,createdAt,updatedAt,isDraft,mergeable,mergeStateStatus,reviewDecision,reviews,comments,latestReviews,reviewRequests,statusCheckRollup,labels
  for list in "$OUT/my-prs.json" "$OUT/review-requested.json"; do
    [ -f "$list" ] || continue
    for url in $(jq -r '.[].url' "$list"); do
      name=$(sed -E 's#^https?://[^/]+/##; s#/pull/#-#; s#/#-#g' <<<"$url")
      fetch "$OUT/pr/$name.json" pr view "$url" --json "$VIEW_FIELDS" --jq '.' && details=$((details + 1))
    done
  done
fi

count() { if [ -f "$1" ]; then jq 'length' "$1"; else echo null; fi; }
jq -n --arg dir "$OUT" --argjson me "$(cat "$OUT/me.json")" \
  --argjson mine "$(count "$OUT/my-prs.json")" --argjson rr "$(count "$OUT/review-requested.json")" \
  --argjson details "$details" --argjson errors "$errors" \
  '{dir: $dir, me: $me.login, myPrs: $mine, reviewRequested: $rr, details: $details, errors: $errors}'
