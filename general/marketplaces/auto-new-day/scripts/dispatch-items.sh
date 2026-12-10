#!/usr/bin/env bash
# dispatch-items.sh: print a JSON array with one entry per item in <date-dir>/dispatch/
# (its files, tmux window, liveness and log idle time). Read-only.
#
# Usage: dispatch-items.sh --date-dir <dir> [--windows-file <f>] [--now <epoch>]
#   --windows-file  lines of "session:window|created-epoch" treated as the live tmux
#                   windows (default: `tmux list-windows -a`; no tmux server = alive null).
#   A window counts as the item's only if it was created on the date dir's day,
#   since window names repeat across days.
set -euo pipefail

usage() { sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "dispatch-items.sh: $*" >&2; exit 2; }

DATE_DIR=""
WINDOWS_FILE=""
NOW=$(date +%s)
while [ $# -gt 0 ]; do
  case "$1" in
    --date-dir)     DATE_DIR="${2:-}"; shift 2 ;;
    --windows-file) WINDOWS_FILE="${2:-}"; shift 2 ;;
    --now)          NOW="${2:-}"; shift 2 ;;
    -h|--help)      usage; exit 0 ;;
    *) die "unknown arg: $1" ;;
  esac
done
[ -n "$DATE_DIR" ] || die "--date-dir is required"
D="$DATE_DIR/dispatch"
[ -d "$D" ] || die "no dispatch dir: $D"
[[ "$NOW" =~ ^[0-9]+$ ]] || die "--now must be epoch seconds"
command -v jq >/dev/null || die "jq missing"

HAS_WINDOWS=0
WINDOWS=""
if [ -n "$WINDOWS_FILE" ]; then
  [ -f "$WINDOWS_FILE" ] || die "windows file missing: $WINDOWS_FILE"
  WINDOWS=$(cat "$WINDOWS_FILE")
  HAS_WINDOWS=1
elif raw=$(tmux list-windows -a -F '#{pane_pid}|#{session_name}:#{window_name}' 2>/dev/null); then
  HAS_WINDOWS=1
  WINDOWS=$(while IFS='|' read -r pid name; do
    age=$(ps -o etimes= -p "$pid" 2>/dev/null | tr -d ' ')
    echo "$name|$([ -n "$age" ] && echo $((NOW - age)))"
  done <<<"$raw")
fi

DAY=$(basename "$DATE_DIR")
DAY_START=$(date -d "$DAY" +%s 2>/dev/null) || die "date dir name is not a date: $DAY"
DAY_END=$(date -d "$DAY +1 day" +%s)

field_for_key() {
  local file="$1" match_col="$2" want_col="$3" value="$4"
  [ -f "$file" ] || return 0
  awk -F'|' -v m="$match_col" -v w="$want_col" -v v="$value" '$m == v { print $w; exit }' "$file"
}

newest_mtime() {
  local best="" f m
  for f in "$@"; do
    [ -f "$f" ] || continue
    m=$(stat -c %Y "$f")
    if [ -z "$best" ] || [ "$m" -gt "$best" ]; then best="$m"; fi
  done
  echo "$best"
}

normalize() { printf '%s' "${1//#/-}"; }

guess_window() {
  local stem="$1" key="$2" newest
  case "$stem" in
    review-*) printf '%s' "${stem#review-}" | sed 's/-\([0-9]*\)$/#\1/'; return ;;
  esac
  [ -n "$key" ] || return 0
  newest=$(find "$DATE_DIR/logs" -maxdepth 1 -name "$key-*.log" ! -name '*.restore.log' -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2-)
  [ -n "$newest" ] && basename "$newest" .log
  return 0
}

is_alive() {
  local session="$1" window="$2" name created
  [ "$HAS_WINDOWS" = 1 ] || { echo null; return; }
  while IFS='|' read -r name created; do
    [ -n "$name" ] || continue
    if [ -n "$session" ] && [ "${name%%:*}" != "$session" ]; then continue; fi
    if [ "$(normalize "${name#*:}")" != "$(normalize "$window")" ]; then continue; fi
    if [ -z "$created" ] || { [ "$created" -ge "$DAY_START" ] && [ "$created" -lt "$DAY_END" ]; }; then
      echo true; return
    fi
  done <<<"$WINDOWS"
  echo false
}

stems=$(find "$D" -maxdepth 1 -type f ! -name '.*' -printf '%f\n' | sed 's/\..*$//' | sort -u)

{
  for stem in $stems; do
    manifest="$D/$stem.json"
    has_manifest=false; key=""; bucket=""; kind="worker"; dispatched_at=null
    if [ -f "$manifest" ]; then
      has_manifest=true
      jq -e 'type == "object"' "$manifest" >/dev/null 2>&1 || die "bad manifest JSON: $manifest"
      key=$(jq -r '.ticket // ""' "$manifest")
      bucket=$(jq -r '.bucket // ""' "$manifest")
      dispatched_at=$(stat -c %Y "$manifest")
    else
      case "$stem" in
        followup-*) kind="status"; bucket="followup"; key="${stem#followup-}" ;;
        inreview-*) kind="status"; bucket="inreview-status"; key="${stem#inreview-}" ;;
        review-*)   key="${stem#review-}" ;;
        *)          key="$stem" ;;
      esac
    fi

    window=$(field_for_key "$D/.items" 2 3 "$key")
    session=""
    [ -n "$window" ] && session=$(field_for_key "$D/.spawn" 2 1 "$window")
    [ "$kind" = worker ] && [ -z "$window" ] && window=$(guess_window "$stem" "$key")

    log=""; log_mtime=""; alive=null
    if [ -n "$window" ]; then
      log="$DATE_DIR/logs/${window//#/-}.log"
      [ -f "$log" ] || log="$DATE_DIR/logs/$window.log"
      log_mtime=$(newest_mtime "$log" "$DATE_DIR/logs/$window.restore.log")
      [ -f "$log" ] || log=""
      alive=$(is_alive "$session" "$window")
    fi

    jq -n \
      --arg item "$stem" --arg kind "$kind" --arg key "$key" --arg bucket "$bucket" \
      --arg session "$session" --arg window "$window" --arg log "$log" \
      --arg log_mtime "$log_mtime" --argjson now "$NOW" \
      --argjson manifest "$has_manifest" --argjson dispatched_at "$dispatched_at" \
      --argjson alive "$alive" \
      --argjson is_done "$([ -f "$D/$stem.done.json" ] && echo true || echo false)" \
      --argjson blocked "$([ -f "$D/$stem.blocked.md" ] && echo true || echo false)" \
      --argjson failed "$([ -f "$D/$stem.failed.json" ] && echo true || echo false)" \
      --argjson checklist "$([ -f "$D/$stem.checklist.json" ] && echo true || echo false)" \
      '{item: $item, kind: $kind, key: $key, bucket: $bucket,
        session: ($session | select(. != "") // null),
        window: ($window | select(. != "") // null),
        manifest: $manifest, dispatchedAt: $dispatched_at,
        done: $is_done, blocked: $blocked, failed: $failed, checklist: $checklist,
        log: ($log | select(. != "") // null),
        logMtime: (($log_mtime | select(. != "") | tonumber) // null),
        idleMin: (($log_mtime | select(. != "") | ($now - tonumber) / 60 | floor) // null),
        alive: $alive}'
  done
} | jq -s '.'
