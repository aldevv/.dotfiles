#!/usr/bin/env bash
# Sourced by hooks. log_event <rule> <detail> [session_id] appends one JSON line to
# the setup event log, so a report can count how often guards deny and lazy files load.
# Never fails the calling hook.
log_event() {
  local dir="${XDG_STATE_HOME:-$HOME/.local/state}/claude-setup"
  mkdir -p "$dir" 2>/dev/null || return 0
  jq -c -n --arg rule "$1" --arg detail "${2:-}" --arg sid "${3:-}" --arg cwd "$PWD" \
    '{ts: (now | todate), rule: $rule, detail: $detail, session: $sid, cwd: $cwd}' \
    >>"$dir/events.jsonl" 2>/dev/null || true
}
