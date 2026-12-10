#!/usr/bin/env bash
# reconcile.sh: for one date dir, mark dispatched workers that ended with no
# done.json / blocked.md as failed, and append one metrics row per finished item.
#
# Usage: reconcile.sh --date-dir <dir> [--idle-min 30] [--state <state.json>]
#                     [--metrics-dir <dir>] [--windows-file <f>] [--now <epoch>]
#   A worker with no done/blocked/failed file whose window is gone, or whose log
#   has been idle --idle-min minutes, gets <ITEM>.failed.json (reason, last 40 log
#   lines) and `state.sh fail <key>`. Metrics rows go to <metrics-dir>/<YYYY-MM>.jsonl
#   (default <state_dir>/metrics), at most one per date+item. Prints a JSON summary.
# Exit: 0 ok, 2 bad input, 3 a state.sh update failed (files and metrics still written).
set -euo pipefail

SCRIPTS_DIR="$(CDPATH= cd "$(dirname "$0")" && pwd)"
usage() { sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "reconcile.sh: $*" >&2; exit 2; }

DATE_DIR=""
IDLE_MIN=30
STATE=""
METRICS_DIR=""
WINDOWS_ARGS=()
NOW=$(date +%s)
while [ $# -gt 0 ]; do
  case "$1" in
    --date-dir)     DATE_DIR="${2:-}"; shift 2 ;;
    --idle-min)     IDLE_MIN="${2:-}"; shift 2 ;;
    --state)        STATE="${2:-}"; shift 2 ;;
    --metrics-dir)  METRICS_DIR="${2:-}"; shift 2 ;;
    --windows-file) WINDOWS_ARGS=(--windows-file "${2:-}"); shift 2 ;;
    --now)          NOW="${2:-}"; shift 2 ;;
    -h|--help)      usage; exit 0 ;;
    *) die "unknown arg: $1" ;;
  esac
done
[ -n "$DATE_DIR" ] || die "--date-dir is required"
[[ "$IDLE_MIN" =~ ^[0-9]+$ ]] || die "--idle-min must be a number"
DATE_DIR=$(CDPATH= cd "$DATE_DIR" && pwd)
STATE_DIR=$(CDPATH= cd "$DATE_DIR/../.." && pwd)
STATE="${STATE:-$STATE_DIR/state.json}"
METRICS_DIR="${METRICS_DIR:-$STATE_DIR/metrics}"
DAY=$(basename "$DATE_DIR")
D="$DATE_DIR/dispatch"
METRICS="$METRICS_DIR/${DAY:0:7}.jsonl"
NOW_ISO=$(date -d "@$NOW" -Iseconds)

items=$("$SCRIPTS_DIR/dispatch-items.sh" --date-dir "$DATE_DIR" --now "$NOW" "${WINDOWS_ARGS[@]}")

state_errors=0
newly_failed=()

last_log_lines() {
  [ -n "$1" ] && [ -f "$1" ] || { echo '[]'; return; }
  tail -n 40 "$1" | sed -E 's/\x1b\[[0-9]*[CG]/ /g; s/\x1b\][^\x07\x1b]*(\x07|\x1b\\)//g; s/\x1bP[^\x1b]*\x1b\\//g; s/\x1b\[[0-9;?<>=$]*[A-Za-z~]//g; s/\x1b[=>()][0-9A-Za-z]?//g' | tr -d '\000-\010\013-\037\177' | jq -R . | jq -s .
}

model_for() {
  local item="$1" window="$2" m
  m=$(jq -r '.model // empty' "$D/$item.json" 2>/dev/null || true)
  if [ -z "$m" ] && [ -n "$window" ] && [ -f "$D/.spawn" ]; then
    m=$(awk -F'|' -v w="$window" '$2 == w { print $5; exit }' "$D/.spawn" | grep -oE -- '--model[ =][^ "]+' | head -1 | sed -E 's/--model[ =]//' || true)
  fi
  echo "$m"
}

while IFS= read -r it; do
  item=$(jq -r .item <<<"$it")
  key=$(jq -r .key <<<"$it")
  is_finished=$(jq -r '.done or .blocked or .failed' <<<"$it")
  [ "$is_finished" = true ] && continue
  alive=$(jq -r .alive <<<"$it")
  idle=$(jq -r '.idleMin // empty' <<<"$it")
  reason=""
  if [ "$alive" = false ]; then
    reason="window gone, no done or blocked file"
  elif [ -n "$idle" ] && [ "$idle" -ge "$IDLE_MIN" ]; then
    reason="log idle ${idle} min, no done or blocked file"
  fi
  [ -n "$reason" ] || continue

  log=$(jq -r '.log // empty' <<<"$it")
  jq -n --arg item "$item" --arg key "$key" --arg reason "$reason" --arg at "$NOW_ISO" \
    --argjson it "$it" --argjson lines "$(last_log_lines "$log")" \
    '{item: $item, key: $key, reason: $reason, failedAt: $at, window: $it.window,
      session: $it.session, log: $it.log, lastLogLines: $lines}' >"$D/$item.failed.json"
  newly_failed+=("$item")
  if [ -n "$key" ] && ! "$SCRIPTS_DIR/state.sh" --state "$STATE" fail "$key" "$reason" >/dev/null; then
    state_errors=1
  fi
done < <(jq -c '.[] | select(.kind == "worker" and .manifest)' <<<"$items")

to_epoch() { [ -n "$1" ] && date -d "$1" +%s 2>/dev/null || true; }

mkdir -p "$METRICS_DIR"
touch "$METRICS"
appended=0
while IFS= read -r it; do
  item=$(jq -r .item <<<"$it")
  grep -qF "\"date\":\"$DAY\",\"item\":\"$item\"" "$METRICS" && continue
  done_json="null"; end=""
  if [ -f "$D/$item.done.json" ]; then
    done_json=$(cat "$D/$item.done.json")
    outcome="done"
    end=$(to_epoch "$(jq -r '.completedAt // empty' <<<"$done_json")")
  elif [ -f "$D/$item.blocked.md" ]; then
    outcome="blocked"
    end=$(stat -c %Y "$D/$item.blocked.md")
  elif [ -f "$D/$item.failed.json" ]; then
    outcome="failed"
    end=$(jq -r '.logMtime // empty' <<<"$it")
  else
    continue
  fi
  jq -cn --arg date "$DAY" --argjson it "$it" --arg model "$(model_for "$item" "$(jq -r '.window // empty' <<<"$it")")" \
    --arg outcome "$outcome" --arg end "$end" --argjson done_rec "$done_json" '
    {date: $date, item: $it.item, key: $it.key, bucket: $it.bucket,
     model: ($model | select(. != "") // null),
     outcome: $outcome,
     verdict: ($done_rec.verdict // null),
     minutes: (if $end != "" and $it.dispatchedAt != null then ((($end | tonumber) - $it.dispatchedAt) / 60 | floor) else null end),
     turns: ($done_rec.turns // null),
     cost_usd: ($done_rec.cost_usd // null),
     commits: (($done_rec.commits // []) | length)}' >>"$METRICS"
  appended=$((appended + 1))
done < <(jq -c '.[] | select(.kind == "worker" and .manifest)' <<<"$items")

jq -n --arg date "$DAY" --argjson items "$items" --argjson appended "$appended" \
  --argjson failed "$(printf '%s\n' "${newly_failed[@]}" | jq -R 'select(. != "")' | jq -s .)" \
  '{date: $date, workers: ([$items[] | select(.kind == "worker" and .manifest)] | length),
    newlyFailed: $failed, metricsAppended: $appended}'
exit $((state_errors * 3))
