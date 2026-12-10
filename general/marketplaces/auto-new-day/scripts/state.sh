#!/usr/bin/env bash
# state.sh: per-item reads and writes of the sweep's state.json under the same
# flock as state-write.sh. Keys that are URLs live in .reviewedPRs, every other
# key in .items. Writers require schemaVersion 2 (run `migrate` once first).
#
# Usage: state.sh [--state <state.json>] <command> ...
#   get <key>                       print the entry (null when absent)
#   set <key> '<json-object>'       deep-merge the object into the entry
#   fail <key> '<reason>'           dispatch.status=failed, dispatch.attempts += 1; prints attempts
#   done <key> [--outcome <o>] [--note <n>]
#                                   move the entry to <state_dir>/done/<file>.json and drop it
#   migrate [--stale-days N]        fold legacy top-level ticket keys and .tickets into .items
#                                   (active, checked within N days, default 14) or done/; backs up first
#   prune [--days N] [--gh]         drop .reviewedPRs entries recorded merged/closed/cleared and older
#                                   than N days (default 30); --gh also asks gh about unknown-state ones
# Exit: 0 ok, 2 bad input, 3 state not migrated, 4 lock timeout or write error.
set -euo pipefail

SCHEMA=2
STATE="${AUTO_NEW_DAY_STATE_DIR:-$HOME/.local/state/auto-new-day}/state.json"
NOW_ISO=$(date -Iseconds)

usage() { sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "state.sh: $1" >&2; exit "${2:-2}"; }

if [ "${1:-}" = "--state" ]; then STATE="${2:-}"; shift 2; fi
CMD="${1:-}"
[ -n "$CMD" ] || { usage >&2; exit 2; }
shift
command -v jq >/dev/null || die "jq missing"
STATE_DIR=$(dirname "$STATE")
LOCK="$STATE.lock"

section_for() {
  case "$1" in
    http://*|https://*) echo reviewedPRs ;;
    *) echo items ;;
  esac
}

done_file_for() {
  local key="$1"
  case "$key" in
    http://*|https://*) key="pr-$(printf '%s' "$key" | sed -E 's#^https?://[^/]+/##; s#/pull/#-#; s#/#-#g')" ;;
  esac
  echo "$STATE_DIR/done/$key.json"
}

read_state() {
  if [ -f "$STATE" ]; then cat "$STATE"; else echo "{\"schemaVersion\": $SCHEMA, \"items\": {}, \"reviewedPRs\": {}}"; fi
}

require_migrated() {
  [ -f "$STATE" ] || return 0
  local v
  v=$(jq -r '.schemaVersion // 0' "$STATE")
  [ "$v" = "$SCHEMA" ] || die "$STATE is schemaVersion $v, run: state.sh --state $STATE migrate" 3
}

write_state() {
  local tmp="$STATE.partial.$$"
  cat >"$tmp" || { rm -f "$tmp"; die "write to $tmp failed" 4; }
  jq -e 'type == "object"' "$tmp" >/dev/null 2>&1 || { rm -f "$tmp"; die "refusing to write non-object JSON" 4; }
  mv -f "$tmp" "$STATE" || die "mv to $STATE failed" 4
}

with_lock() {
  mkdir -p "$STATE_DIR"
  exec 9>"$LOCK"
  flock -w 30 9 || die "timed out waiting for $LOCK" 4
  "$@"
}

cmd_get() {
  local key="${1:-}"
  [ -n "$key" ] || die "get needs <key>"
  read_state | jq --arg s "$(section_for "$key")" --arg k "$key" '.[$s][$k] // null'
}

cmd_set() {
  local key="${1:-}" patch="${2:-}"
  [ -n "$key" ] && [ -n "$patch" ] || die "set needs <key> <json-object>"
  jq -e 'type == "object"' <<<"$patch" >/dev/null 2>&1 || die "set: value must be a JSON object"
  require_migrated
  read_state | jq --arg s "$(section_for "$key")" --arg k "$key" --argjson p "$patch" \
    '.[$s] = (.[$s] // {}) | .[$s][$k] = ((.[$s][$k] // {}) * $p)' | write_state
}

cmd_fail() {
  local key="${1:-}" reason="${2:-}"
  [ -n "$key" ] && [ -n "$reason" ] || die "fail needs <key> <reason>"
  require_migrated
  read_state | jq --arg s "$(section_for "$key")" --arg k "$key" --arg r "$reason" --arg now "$NOW_ISO" '
    .[$s] = (.[$s] // {})
    | .[$s][$k] = (.[$s][$k] // {})
    | .[$s][$k].dispatch = ((.[$s][$k].dispatch // {})
        | .status = "failed" | .failedAt = $now | .failReason = $r
        | .attempts = ((.attempts // 0) + 1))' | write_state
  cmd_get "$key" | jq '.dispatch.attempts'
}

cmd_done() {
  local key="${1:-}" outcome="done" note=""
  [ -n "$key" ] || die "done needs <key>"
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --outcome) outcome="${2:-}"; shift 2 ;;
      --note)    note="${2:-}"; shift 2 ;;
      *) die "done: unknown arg $1" ;;
    esac
  done
  require_migrated
  local section entry out
  section=$(section_for "$key")
  entry=$(cmd_get "$key")
  out=$(done_file_for "$key")
  mkdir -p "$STATE_DIR/done"
  jq --arg k "$key" --arg o "$outcome" --arg n "$note" --arg now "$NOW_ISO" \
    '(. // {}) + {key: $k, outcome: $o, archivedAt: $now} + (if $n == "" then {} else {note: $n} end)' \
    <<<"$entry" >"$out"
  read_state | jq --arg s "$section" --arg k "$key" 'del(.[$s][$k])' | write_state
  echo "$out"
}

legacy_summary() {
  jq '{schemaVersion: (.schemaVersion // null),
       legacyTopLevelKeys: ([keys[] | select(test("^[A-Z][A-Z0-9]*-[0-9]+$"))] | length),
       tickets: ((.tickets // {}) | length),
       items: ((.items // {}) | length),
       reviewedPRs: ((.reviewedPRs // {}) | length),
       reviewedPRsStrings: ([(.reviewedPRs // {})[] | strings] | length),
       bytes: (tostring | length)}'
}

cmd_migrate() {
  local stale_days=14
  while [ $# -gt 0 ]; do
    case "$1" in
      --stale-days) stale_days="${2:-}"; shift 2 ;;
      *) die "migrate: unknown arg $1" ;;
    esac
  done
  [[ "$stale_days" =~ ^[0-9]+$ ]] || die "--stale-days must be a number"
  [ -f "$STATE" ] || die "no state file at $STATE"
  jq -e 'type == "object"' "$STATE" >/dev/null 2>&1 || die "$STATE is not a JSON object"

  local before
  before=$(legacy_summary <"$STATE")
  if jq -e --argjson v "$SCHEMA" '.schemaVersion == $v and (.tickets == null)
       and ([keys[] | select(test("^[A-Z][A-Z0-9]*-[0-9]+$"))] | length == 0)' "$STATE" >/dev/null; then
    jq -n --argjson b "$before" '{migrated: false, reason: "already schemaVersion 2", before: $b}'
    return 0
  fi

  local backup
  backup="$STATE.bak.$(date +%Y%m%dT%H%M%S)"
  cp -p "$STATE" "$backup"

  local cutoff plan
  cutoff=$(date -d "-$stale_days days" -Iseconds)
  plan=$(jq --arg cutoff "$cutoff" '
    def closed: (.state // "" | test("left-active-status|merged|closed|done|archived"; "i"));
    def ts: ([.lastCheckedAt, .firstSeenAt] | map(select(type == "string")) | max // "");
    . as $root
    | ([keys[] | select(test("^[A-Z][A-Z0-9]*-[0-9]+$"))]) as $top
    | ([$top[], ((.tickets // {}) | keys[])] | unique) as $legacy
    | [ $legacy[] as $k
        | (($root[$k] // {}) * (($root.tickets // {})[$k] // {}) * (($root.items // {})[$k] // {})) as $e
        | {key: $k, entry: $e,
           to: (if (($root.items // {}) | has($k)) then "items"
                elif ($e | closed) or (($e | ts) < $cutoff) then "done"
                else "items" end)} ]' "$STATE")

  mkdir -p "$STATE_DIR/done"
  local k f
  while IFS= read -r k; do
    f=$(done_file_for "$k")
    [ -e "$f" ] && f="${f%.json}.migrated.json"
    jq --arg k "$k" --arg now "$NOW_ISO" '.[] | select(.key == $k) | .entry
        + {key: $k, outcome: (.entry.outcome // "migrated-stale"), archivedAt: $now}' <<<"$plan" >"$f"
  done < <(jq -r '.[] | select(.to == "done") | .key' <<<"$plan")

  jq --argjson plan "$plan" --argjson v "$SCHEMA" '
    ([keys[] | select(test("^[A-Z][A-Z0-9]*-[0-9]+$"))]) as $top
    | reduce $top[] as $k (.; del(.[$k]))
    | del(.tickets)
    | .items = ((.items // {}) + ([$plan[] | select(.to == "items") | {(.key): .entry}] | add // {}))
    | .reviewedPRs = ((.reviewedPRs // {}) | map_values(if type == "string" then {reviewedAt: .} else . end))
    | .schemaVersion = $v' "$STATE" | write_state

  jq -n --argjson b "$before" --argjson a "$(legacy_summary <"$STATE")" --argjson plan "$plan" --arg backup "$backup" \
    '{migrated: true, backup: $backup, before: $b, after: $a,
      movedToItems: [$plan[] | select(.to == "items") | .key],
      movedToDone: [$plan[] | select(.to == "done") | .key]}'
}

cmd_prune() {
  local days=30 use_gh=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --days) days="${2:-}"; shift 2 ;;
      --gh)   use_gh=1; shift ;;
      *) die "prune: unknown arg $1" ;;
    esac
  done
  [[ "$days" =~ ^[0-9]+$ ]] || die "--days must be a number"
  require_migrated
  [ -f "$STATE" ] || { echo '{"pruned": []}'; return 0; }

  local cutoff old_unknown closed_urls url st
  cutoff=$(date -d "-$days days" -Iseconds)
  old_unknown=$(jq -r --arg c "$cutoff" '
    (.reviewedPRs // {}) | to_entries[]
    | select(([.value.lastCheckedAt, .value.reviewedAt, .value.dispatchedAt, .value.at] | map(select(type == "string")) | max // "") < $c)
    | select((.value.lastReviewState // "" | test("MERGED|CLOSED|CLEARED|APPROVED")) | not)
    | .key' "$STATE")
  closed_urls="[]"
  if [ "$use_gh" = 1 ]; then
    for url in $old_unknown; do
      st=$(gh pr view "$url" --json state --jq .state 2>/dev/null || true)
      case "$st" in
        MERGED|CLOSED) closed_urls=$(jq --arg u "$url" '. + [$u]' <<<"$closed_urls") ;;
      esac
    done
  fi

  local pruned
  pruned=$(jq --arg c "$cutoff" --argjson extra "$closed_urls" '
    [(.reviewedPRs // {}) | to_entries[]
     | select(([.value.lastCheckedAt, .value.reviewedAt, .value.dispatchedAt, .value.at] | map(select(type == "string")) | max // "") < $c)
     | select((.value.lastReviewState // "" | test("MERGED|CLOSED|CLEARED|APPROVED")) or (.key as $k | $extra | index($k)))
     | .key]' "$STATE")
  read_state | jq --argjson p "$pruned" '.reviewedPRs |= with_entries(select(.key as $k | $p | index($k) | not))' | write_state
  jq -n --argjson p "$pruned" '{pruned: $p, count: ($p | length)}'
}

case "$CMD" in
  get)     cmd_get "$@" ;;
  set)     with_lock cmd_set "$@" ;;
  fail)    with_lock cmd_fail "$@" ;;
  done)    with_lock cmd_done "$@" ;;
  migrate) with_lock cmd_migrate "$@" ;;
  prune)   with_lock cmd_prune "$@" ;;
  -h|--help) usage ;;
  *) die "unknown command: $CMD" ;;
esac
