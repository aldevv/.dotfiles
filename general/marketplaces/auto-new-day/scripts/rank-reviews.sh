#!/usr/bin/env bash
# rank-reviews.sh: rank review-requested PRs and cap them, instead of "newest N".
#
# Usage: rank-reviews.sh [--profile <profile.json>] [--cap N] [--now <iso>] [<prs.json>|-]
#   Input: JSON array of {url, repo ("owner/name" or "name"), createdAt, updatedAt,
#          reRequested?, mentioned?, reviewedByMe?}.
#   Order: profile priority_repos (earlier = higher), re-request or mention, age
#   bucket (>7d, >2d, newer), then most recently updated. One slot of the cap is
#   kept (cap 2+) for the oldest PR not yet reviewed by me. Cap = --cap, else
#   profile caps.review_prs_per_sweep, else 5.
#   Output: {selected: [...], backlog: [...]}, each entry plus ageDays, rank, why.
set -euo pipefail

usage() { sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "rank-reviews.sh: $*" >&2; exit 2; }

PROFILE=""
CAP=""
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
INPUT="-"
while [ $# -gt 0 ]; do
  case "$1" in
    --profile) PROFILE="${2:-}"; shift 2 ;;
    --cap)     CAP="${2:-}"; shift 2 ;;
    --now)     NOW="${2:-}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    -*)        [ "$1" = "-" ] && { INPUT="-"; shift; continue; }; die "unknown arg: $1" ;;
    *)         INPUT="$1"; shift ;;
  esac
done

PRIORITY='[]'
if [ -n "$PROFILE" ]; then
  jq -e 'type == "object"' "$PROFILE" >/dev/null 2>&1 || die "profile is not a JSON object: $PROFILE"
  PRIORITY=$(jq -c '.priority_repos // []' "$PROFILE")
  [ -n "$CAP" ] || CAP=$(jq -r '.caps.review_prs_per_sweep // empty' "$PROFILE")
fi
CAP="${CAP:-5}"
[[ "$CAP" =~ ^[0-9]+$ ]] || die "cap must be a number: $CAP"
NOW_EPOCH=$(date -d "$NOW" +%s 2>/dev/null) || die "bad --now: $NOW"

prs=$(cat "$INPUT") || die "cannot read $INPUT"
jq -e 'type == "array" and all(.[]; type == "object" and (.url | type) == "string")' <<<"$prs" >/dev/null 2>&1 \
  || die "input must be a JSON array of objects with a url"

jq --argjson prio "$PRIORITY" --argjson cap "$CAP" --argjson now "$NOW_EPOCH" '
  def epoch: if type == "string" then (sub("\\.[0-9]+"; "") | sub("(Z|[+-][0-9]{2}:[0-9]{2})$"; "") | strptime("%Y-%m-%dT%H:%M:%S") | mktime) else 0 end;
  def repo_name: (.repo // (.url | capture("github.com/[^/]+/(?<r>[^/]+)/").r) // "") | split("/") | last;
  def prio_rank: repo_name as $r | ($prio | index($r)) as $i | if $i == null then ($prio | length) else $i end;
  map(. + {ageDays: (($now - (.createdAt | epoch)) / 86400 | floor)})
  | map(. + {
      key: [prio_rank,
            (if (.reRequested // false) or (.mentioned // false) then 0 else 1 end),
            (if .ageDays > 7 then 0 elif .ageDays > 2 then 1 else 2 end),
            (0 - (.updatedAt | epoch))],
      why: ([ (if prio_rank < ($prio | length) then "priority repo" else empty end),
              (if .reRequested // false then "re-requested" else empty end),
              (if .mentioned // false then "mentioned" else empty end),
              "\(.ageDays)d old" ] | join(", "))})
  | sort_by(.key)
  | (if $cap < 2 then .[0:$cap] else .[0:($cap - 1)] end) as $top
  | ([.[] | select((.reviewedByMe // false) | not)] - $top | sort_by(.createdAt | epoch) | .[0:1]
     | map(.why += ", oldest unreviewed")) as $oldest
  | (if $cap < 2 then $top
     elif ($oldest | length) == 1 then $top + $oldest
     else .[0:$cap] end) as $selected
  | ($selected | map(.url)) as $picked
  | {selected: ($selected | to_entries | map(.value + {rank: (.key + 1)} | del(.key))),
     backlog: ([.[] | select(.url as $u | $picked | index($u) | not)] | map(del(.key)))}
' <<<"$prs"
