#!/usr/bin/env bash
# Tag AUTO-* windows named "<...>#<pr>" with how long their PR has been open.
# Sets the window option @pr-age to 15, 20, 25... once the PR is open more than
# 15 days (unset otherwise); tmux.conf renders it in red after the window name.
# The window name itself never changes, so name-based dedupe keeps working.
#
# Usage: pr-age-tag.sh [<tmux-target>]   (no target = every AUTO-* window)
# Best-effort: always exits 0.

MIN_DAYS=15
STEP=5

tag_window() {
  local win_id=$1 name=$2 dir=$3
  local pr=${name##*#}
  [[ $name == *#* && $pr =~ ^[0-9]+$ ]] || return 0

  local remote repo
  remote=$(git -C "$dir" remote get-url origin 2>/dev/null) || return 0
  repo=$(sed -E 's#(\.git)?$##; s#^.*[:/]([^/]+/[^/]+)$#\1#' <<<"$remote")

  local created state
  read -r created state < <(gh pr view "$pr" -R "$repo" --json createdAt,state \
    --jq '"\(.createdAt) \(.state)"' 2>/dev/null) || return 0
  [ -n "$created" ] || return 0

  local days=$(( ($(date +%s) - $(date -d "$created" +%s)) / 86400 ))
  if [ "$state" = OPEN ] && [ "$days" -gt "$MIN_DAYS" ]; then
    tmux set-option -w -t "$win_id" @pr-age "$(( days / STEP * STEP ))"
  else
    tmux set-option -w -u -t "$win_id" @pr-age 2>/dev/null
  fi
}

FMT=$'#{session_name}\t#{window_id}\t#{window_name}\t#{pane_current_path}'
if [ -n "${1:-}" ]; then
  windows=$(tmux display-message -p -t "$1" "$FMT" 2>/dev/null)
else
  windows=$(tmux list-windows -a -F "$FMT" 2>/dev/null)
fi

while IFS=$'\t' read -r session win_id name dir; do
  [[ $session == AUTO-* ]] || continue
  tag_window "$win_id" "$name" "$dir"
done <<<"$windows"
exit 0
