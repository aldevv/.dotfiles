#!/usr/bin/env bash
# prune-state.sh: retention for the sweep state dir. Gzips dates/<DATE>/logs/*.log
# older than --gzip-days, deletes dates/<DATE>/logs older than --delete-days, and
# moves closed-windows.md entries from past months into closed-windows/<YYYY-MM>.md.
# Keeps state.json, done/ and every other dates/ file.
#
# Usage: prune-state.sh [--state-dir <d>] [--dry-run] [--gzip-days 7] [--delete-days 30] [--today <YYYY-MM-DD>]
set -euo pipefail

usage() { sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "prune-state.sh: $*" >&2; exit 2; }

STATE_DIR="${AUTO_NEW_DAY_STATE_DIR:-$HOME/.local/state/auto-new-day}"
DRY_RUN=0
GZIP_DAYS=7
DELETE_DAYS=30
TODAY=$(date +%Y-%m-%d)
while [ $# -gt 0 ]; do
  case "$1" in
    --state-dir)   STATE_DIR="${2:-}"; shift 2 ;;
    --dry-run)     DRY_RUN=1; shift ;;
    --gzip-days)   GZIP_DAYS="${2:-}"; shift 2 ;;
    --delete-days) DELETE_DAYS="${2:-}"; shift 2 ;;
    --today)       TODAY="${2:-}"; shift 2 ;;
    -h|--help)     usage; exit 0 ;;
    *) die "unknown arg: $1" ;;
  esac
done
[ -d "$STATE_DIR" ] || die "no state dir: $STATE_DIR"
[[ "$GZIP_DAYS" =~ ^[0-9]+$ && "$DELETE_DAYS" =~ ^[0-9]+$ ]] || die "day counts must be numbers"
[ "$GZIP_DAYS" -le "$DELETE_DAYS" ] || die "--gzip-days must not exceed --delete-days"
date -d "$TODAY" >/dev/null 2>&1 || die "bad --today: $TODAY"

GZIP_BEFORE=$(date -d "$TODAY -$GZIP_DAYS days" +%Y-%m-%d)
DELETE_BEFORE=$(date -d "$TODAY -$DELETE_DAYS days" +%Y-%m-%d)
THIS_MONTH=${TODAY:0:7}

act() {
  echo "$*"
  [ "$DRY_RUN" = 1 ] || "$@"
}

for logs in "$STATE_DIR"/dates/*/logs; do
  [ -d "$logs" ] || continue
  day=$(basename "$(dirname "$logs")")
  [[ "$day" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || continue
  if [[ "$day" < "$DELETE_BEFORE" ]]; then
    act rm -rf "$logs"
  elif [[ "$day" < "$GZIP_BEFORE" ]]; then
    while IFS= read -r -d '' f; do
      act gzip -9 "$f"
    done < <(find "$logs" -maxdepth 1 -type f -name '*.log' -print0 | sort -z)
  fi
done

CW="$STATE_DIR/closed-windows.md"
[ -f "$CW" ] || exit 0
old_months=$(grep -oE '^- [0-9]{4}-[0-9]{2}' "$CW" | cut -c3- | sort -u | awk -v m="$THIS_MONTH" '$0 < m')
[ -n "$old_months" ] || exit 0

for month in $old_months; do
  n=$(grep -c "^- $month-" "$CW" || true)
  echo "rotate $n closed-windows.md entries from $month -> closed-windows/$month.md"
done
[ "$DRY_RUN" = 1 ] && exit 0

mkdir -p "$STATE_DIR/closed-windows"
keep="$CW.partial.$$"
awk -v m="$THIS_MONTH" -v dir="$STATE_DIR/closed-windows" '
  /^- [0-9][0-9][0-9][0-9]-[0-9][0-9]/ { month = substr($0, 3, 7) }
  month != "" && month < m { print >> (dir "/" month ".md"); next }
  { print }
' "$CW" >"$keep"
mv -f "$keep" "$CW"
