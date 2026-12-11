#!/usr/bin/env bash
# Decide whether a dispatched claude may be launched in an untrusted folder,
# and answer Claude Code's workspace-trust dialog when it is safe to.
#
# Usage:
#   trust-gate.sh check <dir>
#     Prints one line and exits:
#       trusted            0  the repo's main root (or <dir>) already has
#                             hasTrustDialogAccepted=true in ~/.claude.json
#       safe               0  not trusted yet, but the checkout adds or changes
#                             nothing under .claude/ or .mcp.json versus
#                             origin/<default branch> (untracked files count)
#       unsafe: <reason>   3  do not launch; write the reason to blocked.md
#
#   trust-gate.sh neutralize <dir>
#     Review checkouts only. Puts every changed .claude/ and .mcp.json path
#     back to origin/<default branch> in the working tree (added ones are
#     removed) so a teammate's PR can't load its own hooks, skills or MCP
#     servers into an unattended session. Commits stay untouched, so
#     `git diff <base>...HEAD` still shows them. Prints the restored paths.
#
#   trust-gate.sh answer <pane> [--timeout <secs>]
#     Watches <pane> (a tmux target, e.g. %12) until claude is ready or the
#     trust dialog shows. On the dialog it selects "Yes, I trust this folder"
#     (Down, then Enter only after the selection is confirmed on screen).
#     Prints answered | ready | timeout | unexpected-selection. Exit 0 for
#     answered/ready, 1 otherwise. Only call it after `check` said safe.
#
# Env: TRUST_GATE_CLAUDE_JSON overrides the config path (tests).
#
# Never writes ~/.claude.json: other claude sessions write it concurrently.

set -euo pipefail

CLAUDE_JSON="${TRUST_GATE_CLAUDE_JSON:-${CLAUDE_CONFIG_DIR:-$HOME}/.claude.json}"
TRUST_TEXT='Yes, I trust this folder'
READY_TEXT='bypass permissions on|Claude Code v[0-9]'

usage() {
  sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

# $1=absolute dir; true when ~/.claude.json marks it trusted.
is_trusted_path() {
  local dir=$1
  [ -f "$CLAUDE_JSON" ] || return 1
  [ "$(jq -r --arg p "$dir" '.projects[$p].hasTrustDialogAccepted // false' "$CLAUDE_JSON" 2>/dev/null)" = "true" ]
}

# $1=repo toplevel; prints origin/<default> or nothing.
default_base() {
  local top=$1 ref
  ref=$(git -C "$top" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)
  if [ -n "$ref" ]; then
    echo "$ref"
    return
  fi
  for ref in origin/main origin/master; do
    if git -C "$top" rev-parse --verify --quiet "$ref" >/dev/null; then
      echo "$ref"
      return
    fi
  done
}

# $1=repo toplevel, $2=base ref; prints changed or untracked agent-config paths.
agent_config_changes() {
  local top=$1 base=$2
  local specs=(':(glob)**/.claude/**' ':(glob)**/.mcp.json')
  {
    git -C "$top" diff --name-only --diff-filter=d "$base" -- "${specs[@]}"
    git -C "$top" ls-files --others --exclude-standard -- "${specs[@]}"
  } | sort -u
}

cmd_check() {
  local dir=${1:-}
  [ -n "$dir" ] || usage
  [ -d "$dir" ] || {
    echo "unsafe: $dir does not exist"
    exit 3
  }
  dir=$(CDPATH= cd "$dir" && pwd -P)

  if ! git -C "$dir" rev-parse --git-dir >/dev/null 2>&1; then
    if is_trusted_path "$dir"; then
      echo trusted
      exit 0
    fi
    echo "unsafe: untrusted folder that is not a git repo; open it once in claude"
    exit 3
  fi

  local common main_root top base changes
  common=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir)
  main_root=$(dirname "$common")
  top=$(git -C "$dir" rev-parse --show-toplevel)

  if is_trusted_path "$main_root" || is_trusted_path "$dir"; then
    echo trusted
    exit 0
  fi

  base=$(default_base "$top")
  if [ -z "$base" ]; then
    echo "unsafe: untrusted repo with no origin default branch to compare .claude/.mcp.json against; open it once in claude"
    exit 3
  fi

  changes=$(agent_config_changes "$top" "$base")
  # A stale local origin ref shows upstream .claude edits as local changes; refresh once before blocking.
  if [ -n "$changes" ]; then
    timeout 30 git -C "$top" fetch -q origin "${base#origin/}" >/dev/null 2>&1 || true
    changes=$(agent_config_changes "$top" "$base")
  fi
  if [ -n "$changes" ]; then
    echo "unsafe: untrusted repo with .claude/.mcp.json changes versus $base ($(echo "$changes" | paste -sd, -)); open it once in claude"
    exit 3
  fi
  echo safe
}

cmd_neutralize() {
  local dir=${1:-} top base path
  [ -n "$dir" ] || usage
  top=$(git -C "$dir" rev-parse --show-toplevel)
  base=$(default_base "$top")
  [ -n "$base" ] || {
    echo "no origin default branch in $top" >&2
    exit 3
  }
  agent_config_changes "$top" "$base" | while IFS= read -r path; do
    if git -C "$top" cat-file -e "$base:$path" 2>/dev/null; then
      git -C "$top" restore --source="$base" --worktree -- "$path"
    else
      rm -f -- "$top/$path"
    fi
    echo "$path"
  done
}

cmd_answer() {
  local pane=${1:-} timeout_s=60
  [ -n "$pane" ] || usage
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --timeout)
        timeout_s=${2:-60}
        shift 2
        ;;
      *) usage ;;
    esac
  done

  local deadline=$((SECONDS + timeout_s)) screen
  while [ "$SECONDS" -lt "$deadline" ]; do
    screen=$(tmux capture-pane -p -t "$pane" 2>/dev/null) || {
      echo timeout
      exit 1
    }
    if grep -qE "$READY_TEXT" <<<"$screen"; then
      echo ready
      exit 0
    fi
    if grep -qF "$TRUST_TEXT" <<<"$screen"; then
      tmux send-keys -t "$pane" Down
      sleep 0.7
      screen=$(tmux capture-pane -p -t "$pane")
      if grep -qE "❯ *$TRUST_TEXT" <<<"$screen"; then
        tmux send-keys -t "$pane" Enter
        echo answered
        exit 0
      fi
      echo unexpected-selection
      exit 1
    fi
    sleep 1
  done
  echo timeout
  exit 1
}

case "${1:-}" in
  check)
    shift
    cmd_check "$@"
    ;;
  neutralize)
    shift
    cmd_neutralize "$@"
    ;;
  answer)
    shift
    cmd_answer "$@"
    ;;
  *) usage ;;
esac
