#!/usr/bin/env bash
# legacy-cleanup.sh: move dead legacy state out of the way, into
# <state_dir>/attic/<today>/ (same relative paths). Never deletes. Nothing to move = no changes.
#   guards/<KEY>/     per-ticket guard dirs of items not dispatched in the last --days days
#   guards-reviews/   the old per-review guard dirs
#   dispatch/         the old top-level dispatch dir, when it holds anything
#   sweep.log         when it is empty
#   *.bak*            backup files older than --days days, in <state_dir> and dates/
#
# Usage: legacy-cleanup.sh [--state-dir <d>] [--days 7] [--today <YYYY-MM-DD>] [--dry-run]
# Prints {moved: [relative paths], attic: <dir>}.
set -euo pipefail

STATE_DIR="${AUTO_NEW_DAY_STATE_DIR:-$HOME/.local/state/auto-new-day}"
DAYS=7
TODAY=$(date +%F)
DRY=0
die() { echo "legacy-cleanup.sh: $*" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --state-dir) STATE_DIR="${2:-}"; shift 2 ;;
    --days)      DAYS="${2:-}"; shift 2 ;;
    --today)     TODAY="${2:-}"; shift 2 ;;
    --dry-run)   DRY=1; shift ;;
    -h|--help)   sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) die "unknown arg: $1" ;;
  esac
done
[[ "$DAYS" =~ ^[0-9]+$ ]] || die "--days must be a number"
date -d "$TODAY" >/dev/null 2>&1 || die "--today is not a date: $TODAY"
[ -d "$STATE_DIR" ] || die "no state dir: $STATE_DIR"
STATE_DIR=$(CDPATH= cd "$STATE_DIR" && pwd)
ATTIC="$STATE_DIR/attic/$TODAY"

# $1=item key; true when dates/<d>/dispatch/ has a file for it within the last DAYS days
dispatched_recently() {
  local i d
  for ((i = 0; i <= DAYS; i++)); do
    d=$(date -d "$TODAY -$i days" +%F)
    compgen -G "$STATE_DIR/dates/$d/dispatch/$1.*" >/dev/null && return 0
  done
  return 1
}

candidates=()
for g in "$STATE_DIR"/guards/*/; do
  [ -d "$g" ] || continue
  key=$(basename "$g")
  [[ "$key" =~ ^[A-Z][A-Z0-9]*-[0-9]+$ ]] || continue
  dispatched_recently "$key" || candidates+=("guards/$key")
done
[ -d "$STATE_DIR/guards-reviews" ] && candidates+=("guards-reviews")
[ -d "$STATE_DIR/dispatch" ] && [ -n "$(ls -A "$STATE_DIR/dispatch")" ] && candidates+=("dispatch")
[ -f "$STATE_DIR/sweep.log" ] && [ ! -s "$STATE_DIR/sweep.log" ] && candidates+=("sweep.log")
while IFS= read -r f; do
  candidates+=("${f#"$STATE_DIR"/}")
done < <(find "$STATE_DIR" -maxdepth 2 \( -path "$STATE_DIR/attic" -o -path "$STATE_DIR/backups" \) -prune \
  -o -type f -name '*.bak*' -mtime "+$DAYS" -print | sort)

moved=()
for rel in "${candidates[@]+"${candidates[@]}"}"; do
  moved+=("$rel")
  [ "$DRY" = 1 ] && continue
  dest="$ATTIC/$rel"
  [ -e "$dest" ] && dest="$dest.$(date +%s%N)"
  mkdir -p "$(dirname "$dest")"
  mv "$STATE_DIR/$rel" "$dest"
done

printf '%s\n' "${moved[@]+"${moved[@]}"}" | jq -R . | jq -s --arg a "$ATTIC" --argjson dry "$([ "$DRY" = 1 ] && echo true || echo false)" \
  '{moved: map(select(. != "")), attic: $a, dryRun: $dry}'
