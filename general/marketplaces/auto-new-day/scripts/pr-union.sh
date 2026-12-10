#!/usr/bin/env bash
# pr-union.sh: union a `gh search prs` result with PR URLs already known (state,
# linked-prs.sh, ticket attachments), so a PR the search index lags on is not
# read as "no PR". Each known URL missing from the search is checked with
# `gh pr view`; open ones are added with recovered = "search lag, recovered".
#
# Usage: pr-union.sh --search <search.json> [--known <urls.json>]... [--state <state.json>]
#   search.json  JSON array of PR objects with .url
#   urls.json    JSON array of URL strings or objects with .url (repeatable)
#   state.json   adds .items[].prUrl and .items[].extraPrUrls[] (space-separated allowed)
#   Output: {prs: [...], recovered: [url], closed: [{url, state}], unresolved: [url]}
set -euo pipefail

usage() { sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "pr-union.sh: $*" >&2; exit 2; }

SEARCH=""
KNOWN_FILES=()
STATE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --search) SEARCH="${2:-}"; shift 2 ;;
    --known)  KNOWN_FILES+=("${2:-}"); shift 2 ;;
    --state)  STATE="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) die "unknown arg: $1" ;;
  esac
done
[ -n "$SEARCH" ] || die "--search is required"
jq -e 'type == "array"' "$SEARCH" >/dev/null 2>&1 || die "search file is not a JSON array: $SEARCH"

known='[]'
for f in "${KNOWN_FILES[@]}"; do
  jq -e 'type == "array"' "$f" >/dev/null 2>&1 || die "known file is not a JSON array: $f"
  known=$(jq -c --argjson k "$known" '$k + map(if type == "string" then . else .url end)' "$f")
done
if [ -n "$STATE" ]; then
  jq -e 'type == "object"' "$STATE" >/dev/null 2>&1 || die "state file is not a JSON object: $STATE"
  known=$(jq -c --argjson k "$known" '$k + [(.items // {})[] | (.prUrl // ""), ((.extraPrUrls // [])[])]' "$STATE")
fi
missing=$(jq -r --slurpfile s "$SEARCH" '
  [.[] | strings | splits("\\s+") | select(test("^https?://"))] | unique
  - ($s[0] | map(.url)) | .[]' <<<"$known")

recovered='[]'; closed='[]'; unresolved='[]'
for url in $missing; do
  if ! pr=$(gh pr view "$url" --json url,number,title,state,headRefName,isDraft,createdAt,updatedAt 2>/dev/null) \
     || ! jq -e 'type == "object"' <<<"$pr" >/dev/null 2>&1; then
    unresolved=$(jq -c --arg u "$url" '. + [$u]' <<<"$unresolved")
    continue
  fi
  state=$(jq -r '.state' <<<"$pr")
  if [ "$state" = "OPEN" ]; then
    recovered=$(jq -c --argjson p "$pr" '. + [$p + {recovered: "search lag, recovered"}]' <<<"$recovered")
  else
    closed=$(jq -c --arg u "$url" --arg s "$state" '. + [{url: $u, state: $s}]' <<<"$closed")
  fi
done

jq --argjson rec "$recovered" --argjson closed "$closed" --argjson unres "$unresolved" \
  '{prs: (. + $rec), recovered: ($rec | map(.url)), closed: $closed, unresolved: $unres}' "$SEARCH"
