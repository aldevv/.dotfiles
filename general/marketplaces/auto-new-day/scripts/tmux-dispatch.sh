#!/usr/bin/env bash
# Spawn (or skip) one auto-new-day dispatch window inside the given tmux session.
# Dedupes by window name. Creates the session on the first window of the sweep,
# adds windows to it for subsequent calls. After spawning, types the slash
# invocation into claude so the child runs immediately.
#
# Usage:
#   tmux-dispatch.sh <session> <window-name> <cwd> <bootstrap-cmd> <slash-invocation> [--log <path>]
#
# Args:
#   session          tmux session name (e.g. AUTO-inreview).
#   window-name      unique window name within the session.
#   cwd              working directory for the new window.
#   bootstrap-cmd    bash command run as the window's pane command. Should
#                    end by `exec`ing an interactive shell so the pane stays
#                    open after the bootstrap finishes.
#   slash-invocation full claude invocation including --dangerously-skip-permissions
#                    and the "/<skill> ..." argv, e.g.
#                    `claude --dangerously-skip-permissions "/fix-bug ..."`.
#   --log <path>     (optional) `tmux pipe-pane` the new window's output to
#                    <path> so the operator can `tail -F` instead of attaching.
#                    Parent dir is created if missing. Ignored when the window
#                    already exists (skipped path).
#
# Before typing the invocation it waits for bootstrap-window.sh to publish its
# outcome (pane options), then runs trust-gate.sh on the pane's cwd. A blocked
# bootstrap or an unsafe untrusted repo means nothing is typed; a review window
# first gets its PR's .claude/.mcp.json changes put back to the base branch
# (trust-gate.sh neutralize) and launches when that makes it safe. When the active
# profile has bucket_models.<bucket> (bucket = session name minus "AUTO-"),
# `--model <m>` is added to the claude command. After launch it starts the
# trust-dialog answerer (safe repos only) and window-watchdog.sh, detached.
#
# Outputs one status line on stdout:
#   spawned       # new session or new window created and slash command sent
#   skipped       # window already exists in the session; nothing changed
#   blocked: ...  # window created, claude not launched; blocked.md path or reason
#   failed: ...   # tmux operation returned non-zero; reason follows

set -u

SESSION=""
WIN_NAME=""
CWD=""
BOOTSTRAP_CMD=""
SLASH_INVOCATION=""
LOG_PATH=""
positional=()
while [ $# -gt 0 ]; do
  case "$1" in
    --log) shift; LOG_PATH=${1:-} ;;
    *)     positional+=("$1") ;;
  esac
  shift
done
SESSION=${positional[0]:-}
WIN_NAME=${positional[1]:-}
CWD=${positional[2]:-}
BOOTSTRAP_CMD=${positional[3]:-}
SLASH_INVOCATION=${positional[4]:-}

die() { echo "failed: $*"; exit 1; }
[ -n "$SESSION" ]          || die "missing <session>"
[ -n "$WIN_NAME" ]         || die "missing <window-name>"
[ -n "$CWD" ]              || die "missing <cwd>"
[ -n "$BOOTSTRAP_CMD" ]    || die "missing <bootstrap-cmd>"
[ -n "$SLASH_INVOCATION" ] || die "missing <slash-invocation>"

SCRIPTS_DIR="$(CDPATH= cd "$(dirname "$0")" && pwd)"

# Archive a prior-day session of this name (rename it with its creation date
# postfix) so a new calendar day starts fresh instead of piling onto yesterday's
# windows. No-op for a same-day session, so within-sweep windows and same-day
# re-runs still dedupe against the live session below.
"$SCRIPTS_DIR/archive-prior-session.sh" "$SESSION" >/dev/null 2>&1 || true

# `=name` forces an exact match. Without it, tmux treats the target as a
# prefix, so "AUTO-inreview" silently resolves to "AUTO-inreview-others".
session_exists=0
tmux has-session -t "=$SESSION" 2>/dev/null && session_exists=1

if [ "$session_exists" = 1 ] && tmux list-windows -t "=$SESSION" -F '#{window_name}' | grep -qx "$WIN_NAME"; then
  echo "skipped"
  exit 0
fi

# spawn
if [ "$session_exists" = 0 ]; then
  tmux new-session -d -s "$SESSION" -n "$WIN_NAME" -c "$CWD" "$BOOTSTRAP_CMD" \
    || die "tmux new-session $SESSION:$WIN_NAME"
else
  tmux new-window -t "=${SESSION}:" -n "$WIN_NAME" -c "$CWD" "$BOOTSTRAP_CMD" \
    || die "tmux new-window $SESSION:$WIN_NAME"
fi

# Pipe the pane's output to a per-window log so the operator can tail -F
# instead of attaching. Truncate (`cat >`) on a fresh spawn so multi-day
# same-named windows don't grow without bound; the skip path bails earlier,
# so an existing window's log is never touched here.
if [ -n "$LOG_PATH" ]; then
  mkdir -p "$(dirname "$LOG_PATH")"
  tmux pipe-pane -o -t "=${SESSION}:${WIN_NAME}" "cat > '$LOG_PATH'" \
    || die "tmux pipe-pane $SESSION:$WIN_NAME -> $LOG_PATH"
fi

PANE=$(tmux display-message -p -t "=${SESSION}:${WIN_NAME}" '#{pane_id}') \
  || die "tmux display-message $SESSION:$WIN_NAME"

# $1=pane option name; prints its value, empty when unset.
pane_opt() { tmux show-options -p -v -t "$PANE" "$1" 2>/dev/null || true; }

# $@=command; runs it fully detached from this script's lifetime.
detach() {
  if command -v setsid >/dev/null 2>&1; then
    setsid -f "$@" </dev/null >/dev/null 2>&1
  else
    nohup "$@" </dev/null >/dev/null 2>&1 &
  fi
}

# Prints the active profile path (same order as the engine skill), or nothing.
profile_path() {
  local p
  for p in "${AUTO_NEW_DAY_PROFILE:-}" "$HOME/.config/auto-new-day/profile.json" "$SCRIPTS_DIR/../profiles/default.json"; do
    [ -n "$p" ] && [ -f "$p" ] && { echo "$p"; return; }
  done
}

LAUNCH_CWD=$CWD
ITEM_PREFIX=""
case "$BOOTSTRAP_CMD" in
  *bootstrap-window.sh*)
    deadline=$((SECONDS + ${DISPATCH_BOOTSTRAP_TIMEOUT:-300}))
    state=""
    while [ "$SECONDS" -lt "$deadline" ]; do
      state=$(pane_opt @and_bootstrap)
      [ -n "$state" ] && break
      # tmux exits 0 with empty output for a missing pane, so check the id too.
      read -r id dead <<<"$(tmux display-message -p -t "$PANE" '#{pane_id} #{pane_dead}' 2>/dev/null)"
      [ -n "${id:-}" ] || die "bootstrap pane exited in $SESSION:$WIN_NAME"
      [ "$dead" = "1" ] && die "bootstrap pane died in $SESSION:$WIN_NAME"
      sleep 0.5
    done
    [ -n "$state" ] || die "bootstrap did not finish within ${DISPATCH_BOOTSTRAP_TIMEOUT:-300}s in $SESSION:$WIN_NAME"
    ITEM_PREFIX=$(pane_opt @and_item_prefix)
    if [ "$state" = "blocked" ]; then
      echo "blocked: ${ITEM_PREFIX:-$SESSION:$WIN_NAME}.blocked.md"
      exit 0
    fi
    LAUNCH_CWD=$(tmux display-message -p -t "$PANE" '#{pane_current_path}')
    ;;
  *)
    # Brief wait so send-keys doesn't fire before the pane's shell prompt is ready.
    sleep 0.3
    ;;
esac

trust=$("$SCRIPTS_DIR/trust-gate.sh" check "$LAUNCH_CWD" 2>&1) || true
if [[ "$trust" == *".claude/.mcp.json changes"* && "$BOOTSTRAP_CMD" == *"--profile review"* ]]; then
  "$SCRIPTS_DIR/trust-gate.sh" neutralize "$LAUNCH_CWD" >/dev/null 2>&1 || true
  trust=$("$SCRIPTS_DIR/trust-gate.sh" check "$LAUNCH_CWD" 2>&1) || true
fi
case "$trust" in
  trusted|safe) ;;
  *)
    reason=${trust#unsafe: }
    if [ -n "$ITEM_PREFIX" ]; then
      mkdir -p "$(dirname "$ITEM_PREFIX")"
      {
        echo "# dispatch blocked"
        echo
        echo "when:   $(date -Iseconds)"
        echo "reason: $reason"
        echo "cwd:    $LAUNCH_CWD"
      } >>"$ITEM_PREFIX.blocked.md"
      echo "blocked: $ITEM_PREFIX.blocked.md"
    else
      echo "blocked: $reason"
    fi
    exit 0
    ;;
esac

profile=$(profile_path)
model=""
if [ -n "$profile" ]; then
  model=$(jq -r --arg b "${SESSION#AUTO-}" '.bucket_models[$b] // empty' "$profile" 2>/dev/null || true)
fi
model_re='^[][A-Za-z0-9._:-]+$'
if [ -n "$model" ] && [[ "$model" =~ $model_re ]] && [[ "$SLASH_INVOCATION" != *"--model"* ]]; then
  # Insert --model right after the first `claude` word of the invocation.
  case "$SLASH_INVOCATION" in
    "claude "*) SLASH_INVOCATION="claude --model $model ${SLASH_INVOCATION#claude }" ;;
    *" claude "*) SLASH_INVOCATION="${SLASH_INVOCATION%% claude *} claude --model $model ${SLASH_INVOCATION#* claude }" ;;
  esac
fi
# Turn off Claude Code's away recap: it prints after the closing block, so the block would not be the last thing on screen.
if [[ "$SLASH_INVOCATION" != *awaySummaryEnabled* ]]; then
  no_recap="--settings '{\"awaySummaryEnabled\":false}'"
  case "$SLASH_INVOCATION" in
    "claude "*) SLASH_INVOCATION="claude $no_recap ${SLASH_INVOCATION#claude }" ;;
    *" claude "*) SLASH_INVOCATION="${SLASH_INVOCATION%% claude *} claude $no_recap ${SLASH_INVOCATION#* claude }" ;;
  esac
fi

# Launch the slash command. The invocation must already be fully quoted by
# the caller — passing it through send-keys verbatim avoids the bracketed-
# paste race that a two-step type-then-Enter sequence introduces.
tmux send-keys -t "$PANE" "$SLASH_INVOCATION" C-m \
  || die "tmux send-keys $SESSION:$WIN_NAME"

[ "$trust" = "safe" ] && detach "$SCRIPTS_DIR/trust-gate.sh" answer "$PANE"
[ -n "$ITEM_PREFIX" ] && detach "$SCRIPTS_DIR/window-watchdog.sh" "$PANE" "$ITEM_PREFIX"

"$SCRIPTS_DIR/pr-age-tag.sh" "=${SESSION}:${WIN_NAME}"

echo "spawned"
