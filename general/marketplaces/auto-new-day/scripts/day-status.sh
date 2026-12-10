#!/usr/bin/env bash
# day-status.sh: write the day's per-item outcome table to <dates>/<DATE>-outcomes.md
# and print a one-line count. Read-only apart from that file.
#
# Usage: day-status.sh --date-dir <dir> [--out <file>|-] [--idle-min 20]
#                      [--windows-file <f>] [--now <epoch>]
#   States: done, blocked, failed (reconcile.sh wrote failed.json), in-flight
#   (window alive, log fresh), stalled (window alive or unknown, log idle
#   --idle-min+), lost (window gone, nothing written), status (status window).
set -euo pipefail

SCRIPTS_DIR="$(CDPATH= cd "$(dirname "$0")" && pwd)"
usage() { sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "day-status.sh: $*" >&2; exit 2; }

DATE_DIR=""
OUT=""
IDLE_MIN=20
WINDOWS_ARGS=()
NOW=$(date +%s)
while [ $# -gt 0 ]; do
  case "$1" in
    --date-dir)     DATE_DIR="${2:-}"; shift 2 ;;
    --out)          OUT="${2:-}"; shift 2 ;;
    --idle-min)     IDLE_MIN="${2:-}"; shift 2 ;;
    --windows-file) WINDOWS_ARGS=(--windows-file "${2:-}"); shift 2 ;;
    --now)          NOW="${2:-}"; shift 2 ;;
    -h|--help)      usage; exit 0 ;;
    *) die "unknown arg: $1" ;;
  esac
done
[ -n "$DATE_DIR" ] || die "--date-dir is required"
[[ "$IDLE_MIN" =~ ^[0-9]+$ ]] || die "--idle-min must be a number"
DATE_DIR=$(CDPATH= cd "$DATE_DIR" && pwd)
DAY=$(basename "$DATE_DIR")
D="$DATE_DIR/dispatch"
OUT="${OUT:-$(dirname "$DATE_DIR")/$DAY-outcomes.md}"

items=$("$SCRIPTS_DIR/dispatch-items.sh" --date-dir "$DATE_DIR" --now "$NOW" "${WINDOWS_ARGS[@]}")

json_or_null() { if [ -f "$1" ]; then cat "$1"; else echo null; fi; }

first_blocker() {
  [ -f "$1" ] || return 0
  local head reason
  head=$(grep -m1 -v '^[[:space:]]*$' "$1" | sed 's/^#* *//' || true)
  reason=$(grep -m1 '^reason:' "$1" | sed 's/^reason: *//' || true)
  if [ -n "$reason" ]; then echo "$head: $reason"; else echo "$head"; fi
}

rows=$(while IFS= read -r it; do
  item=$(jq -r .item <<<"$it")
  jq -c --argjson idle_min "$IDLE_MIN" \
    --argjson done_rec "$(json_or_null "$D/$item.done.json")" \
    --argjson failed "$(json_or_null "$D/$item.failed.json")" \
    --argjson checklist "$(json_or_null "$D/$item.checklist.json")" \
    --arg blocker "$(first_blocker "$D/$item.blocked.md")" '
    def e2e:
      if $checklist == null then "-"
      else ([$checklist.items[]? | select(.name | test("fix proven|e2e|live"; "i")) | .evidence // "" | ascii_downcase][0]) as $ev
        | if $ev == null then "-"
          elif ($ev | test("no live|not live|unverified")) then (if ($ev | test("mock")) then "mock" else "none" end)
          elif ($ev | test("live")) then "live"
          elif ($ev | test("mock")) then "mock"
          else "none" end
      end;
    . + {state: (
           if .kind == "status" then "status"
           elif .done then "done"
           elif .failed then "failed"
           elif .blocked then "blocked"
           elif .alive == false then "lost"
           elif .idleMin == null then (if .alive == true then "in-flight" else "lost" end)
           elif .idleMin >= $idle_min then "stalled"
           else "in-flight" end),
         ready: (if .bucket == "inreview-others" or .kind == "status" or $done_rec == null then "-"
                 else ($done_rec.verdict // "-") end),
         e2e: e2e,
         blocker: (if $blocker != "" then $blocker
                   elif $failed != null then $failed.reason
                   elif ($done_rec.verdict // "") == "no" then ($done_rec.reason // "-")
                   else "-" end)}' <<<"$it"
done < <(jq -c '.[]' <<<"$items"))

summary=$(jq -rs --arg day "$DAY" '
  def n(s): map(select(.state == s)) | length;
  "\($day): \(length) items, done \(n("done")), blocked \(n("blocked")), failed \(n("failed")), in-flight \(n("in-flight")), stalled \(n("stalled")), lost \(n("lost")), status \(n("status"))"' <<<"$rows")

table=$(jq -rs '
  def cell: tostring | gsub("\\|"; "\\|") | gsub("\n"; " ") | if length > 140 then .[0:137] + "..." else . end;
  .[] | "| \(.item | cell) | \(.window // "-" | cell) | \(.state) | \(.ready | cell) | \(.e2e) | \(.blocker | cell) |"' <<<"$rows")

doc=$(cat <<EOF
# Outcomes $DAY

$summary (generated $(date -d "@$NOW" -Iseconds))

| Item | Window | State | Ready to push | e2e | First blocker |
|---|---|---|---|---|---|
$table
EOF
)

if [ "$OUT" = "-" ]; then
  printf '%s\n' "$doc"
else
  printf '%s\n' "$doc" >"$OUT"
fi
echo "$summary"
