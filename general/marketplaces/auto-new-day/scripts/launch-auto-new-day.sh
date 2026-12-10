#!/usr/bin/env bash
# Start the auto-new-day sweep in the AUTO-new-day tmux session (one `sweep`
# window) and attach $TERMINAL (fallback kitty) when a display exists.
# Invoked by auto-new-day-sweep.service on weekday mornings (inspect the
# schedule with --show-time, change it with --set-time HH:MM).
# The sweep pane runs scripts/run-sweep.sh: headless `claude -p` with caps and
# a watchdog, then an interactive `claude --resume` of the same conversation,
# so the window stays open for the operator. Under systemd the launcher waits
# for the sweep and exits with its result, so OnFailure= fires on a failed run.
# The sweep creates the other AUTO-* sessions lazily (one per bucket with work).
# Its pre-sweep cleanup closes idle AUTO-* windows created before today (busy
# ones and the sweep's own session are kept, every closed conversation is
# logged with its resume command). The launcher only manages AUTO-new-day.

set -u

# --- args ---
DRY_RUN=0
INSTALL=0
SHOW_TIME=0
SET_TIME=""
FORCE=0
RESUME=0
DATE_PHRASE=""
# Case-insensitive: lowercase the env var before matching.
case "$(printf '%s' "${AUTO_NEW_DAY_DRY_RUN:-}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')" in
  1|true|yes) DRY_RUN=1 ;;
esac
case "$(printf '%s' "${AUTO_NEW_DAY_FORCE:-}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')" in
  1|true|yes) FORCE=1 ;;
esac
DATE_TOKENS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run|-n)  DRY_RUN=1 ;;
    --force|-f)    FORCE=1 ;;
    --resume)      RESUME=1 ;;
    --install)     INSTALL=1 ;;
    --show-time)   SHOW_TIME=1 ;;
    --date)
      shift
      [ -z "${1:-}" ] && { echo "ERROR: --date requires a value" >&2; exit 1; }
      DATE_TOKENS+=( "$1" )
      ;;
    --set-time)
      shift
      SET_TIME="${1:-}"
      if [ -z "$SET_TIME" ]; then
        echo "ERROR: --set-time requires HH:MM (e.g. --set-time 06:30)" >&2
        exit 1
      fi
      ;;
    -h|--help)
      cat <<'EOF'
Usage: launch-auto-new-day.sh [--dry-run | --force | --resume | --install | --show-time | --set-time HH:MM | --date <date> | <date> [<date>...]]

Without flags: opens $TERMINAL (fallback kitty) attached to a fresh tmux
session running the /auto-new-day sweep.

--dry-run (or AUTO_NEW_DAY_DRY_RUN=1):
  - uses tmux session "AUTO-new-day-dryrun" so a real run isn't disturbed
  - the sweep runs discovery only and writes the per-day create.md
    checkpoint at <state_dir>/dates/<date>-dryrun-create.md;
    no per-ticket tmux session is spawned and no child claude is launched
  - skips all state writes

--force (or AUTO_NEW_DAY_FORCE=1):
  - ignores the per-repo dispatch markers (.inreview/, .inprogress/,
    .inreview-others/) so tickets and PRs are re-dispatched even if a
    marker says they were already handled
  - existing markers are left in place; new ones are still written on
    dispatch
  - composes with --dry-run

--date <date>  or  positional <date> tokens:
  - replays the dispatch plan saved at <state_dir>/dates/<DATE>-create.md
  - accepts: today, yesterday, "june 16", "last friday", 2026-06-16, etc.
    Multi-word phrases can be passed as separate positional args
    (e.g. `launch-auto-new-day.sh june 16`) or quoted with --date.
  - no Linear MCP calls, no gh PR fetches; re-spawns any windows from the
    saved plan that aren't already in their tmux session
  - mutually exclusive with --install / --show-time / --set-time

--resume:
  - restore-after-reboot shortcut: replays the MOST RECENT saved dispatch
    plan (auto-picks the newest dates/<DATE>-create.md) so you don't have to
    remember which day it was. Same no-discovery replay as --date, just with
    the date resolved for you.
  - re-spawns only the dispatched worker windows from that plan that aren't
    already running; AUTO-followup / AUTO-ready-to-merge windows are rebuilt
    by the next real sweep, not by resume.
  - composes with --force; mutually exclusive with --date / --install /
    --show-time / --set-time

--install:
  - installs the user systemd unit files from references/systemd/
  - enables and starts auto-new-day-sweep.timer (Mon..Fri morning America/Bogota)
  - prints the next scheduled fire
  - safe to re-run; just refreshes the installed copies

--show-time:
  - prints the OnCalendar line from the installed timer file
  - prints the next scheduled fire (systemctl --user list-timers)
  - read-only

--set-time HH:MM:
  - rewrites OnCalendar in BOTH the installed timer file and the source copy
    under references/systemd/ (so a later --install does not regress it)
  - keeps Mon..Fri and America/Bogota
  - runs daemon-reload, restarts the timer, suppresses Persistent catch-up,
    prints the next scheduled fire
EOF
      exit 0
      ;;
    *)
      # Anything else is treated as a positional date token. Multiple are joined
      # back into one phrase by resolve-date.sh, so `june 16` works without quoting.
      DATE_TOKENS+=( "$1" )
      ;;
  esac
  shift
done
if [ ${#DATE_TOKENS[@]} -gt 0 ]; then
  DATE_PHRASE="${DATE_TOKENS[*]}"
fi

log() { printf '%s %s\n' "$(date -Iseconds)" "$*" >&2; }

# --resume: resolve the newest saved plan into a concrete date, then reuse the
# exact --date replay path below. Fail loud here (before spawning a terminal)
# when nothing is saved or the operator combined it with an explicit --date.
if [ "$RESUME" = "1" ]; then
  if [ -n "$DATE_PHRASE" ]; then
    echo "ERROR: --resume and --date are mutually exclusive" >&2
    exit 1
  fi
  DATE_PHRASE=$("$(dirname "$0")/resolve-resume-date.sh") || exit 1
  log "resume: newest saved plan is $DATE_PHRASE"
fi

# --- install mode (setup, then exit) ---
if [ "$INSTALL" = "1" ]; then
  SKILL_DIR="$(cd "$(dirname "$0")/.." && pwd)"
  SRC_DIR="$SKILL_DIR/references/systemd"
  DST_DIR="$HOME/.config/systemd/user"

  if [ ! -f "$SRC_DIR/auto-new-day-sweep.service" ] || [ ! -f "$SRC_DIR/auto-new-day-sweep.timer" ]; then
    echo "ERROR: unit files not found under $SRC_DIR" >&2
    exit 1
  fi

  # Install defaults come from the active profile (env still overrides), so
  # `--install` after `setup` auto-wires the timer to the same state dir /
  # working root / timezone the sweep uses.
  _prof="${AUTO_NEW_DAY_PROFILE:-$HOME/.config/auto-new-day/profile.json}"
  # $1=jq path into the profile; empty if unset/missing; expands a leading ~.
  _pget() { [ -f "$_prof" ] && jq -r "$1 // empty" "$_prof" 2>/dev/null | sed "s#^~#$HOME#"; }
  _sd="${AUTO_NEW_DAY_STATE_DIR:-$(_pget .state_dir)}"; _sd="${_sd:-$HOME/.local/state/auto-new-day}"
  _wr="${AUTO_NEW_DAY_WORKING_ROOT:-$(_pget .working_root)}"; _wr="${_wr:-$HOME}"
  _tzval="${AUTO_NEW_DAY_TZ:-$(_pget .tz)}"; _tz="${_tzval:+ $_tzval}"
  _pre="${AUTO_NEW_DAY_PRE_SWEEP_DIR:-$(_pget .pre_sweep_dir)}"

  echo "==> creating dirs (state dir: $_sd)"
  mkdir -p "$DST_DIR" "$HOME/.cache/auto-new-day-sweep" \
           "$_sd/dispatch" "$_sd/done"

  echo "==> stopping timer (if running) to avoid mid-cp race"
  systemctl --user stop auto-new-day-sweep.timer prs-status.timer 2>/dev/null || true

  echo "==> installing unit files (substituting launcher path, dirs, timezone, slash, profile, pre-sweep dir)"
  # A domain pack can point the unit's ExecStart at its own entrypoint (which
  # then delegates back here); default is this launcher.
  _launcher="${AUTO_NEW_DAY_LAUNCHER:-$SKILL_DIR/scripts/launch-auto-new-day.sh}"
  _slash="${AUTO_NEW_DAY_SLASH:-/auto-new-day:new-day}"
  for _u in auto-new-day-sweep.service auto-new-day-sweep.timer auto-new-day-notify-failure.service prs-status.service prs-status.timer; do
    sed -e "s#__LAUNCHER__#$_launcher#g" \
      -e "s#__SCRIPTS_DIR__#$SKILL_DIR/scripts#g" \
      -e "s#__WORKING_ROOT__#$_wr#g" \
      -e "s#__STATE_DIR__#$_sd#g" \
      -e "s#__TZ__#$_tz#g" \
      -e "s#__SLASH__#$_slash#g" \
      -e "s#__PROFILE__#$_prof#g" \
      -e "s#__PRE_SWEEP_DIR__#$_pre#g" \
      "$SRC_DIR/$_u" >"$DST_DIR/$_u"
  done

  echo "==> reloading systemd"
  systemctl --user daemon-reload

  echo "==> enabling timer"
  systemctl --user enable --now auto-new-day-sweep.timer prs-status.timer
  mkdir -p "$HOME/.local/bin"
  ln -sf "$SKILL_DIR/scripts/prs-status" "$HOME/.local/bin/prs-status"
  ln -sf "$SKILL_DIR/scripts/prs-status-tray" "$HOME/.local/bin/prs-status-tray"

  echo "==> next fire:"
  systemctl --user list-timers auto-new-day-sweep.timer prs-status.timer --no-pager
  echo
  echo "done. test now with: $0 --dry-run"
  exit 0
fi

# --- show/set schedule mode (inspect or update timer, then exit) ---
TIMER_DST="$HOME/.config/systemd/user/auto-new-day-sweep.timer"
TIMER_SRC="$(cd "$(dirname "$0")/.." && pwd)/references/systemd/auto-new-day-sweep.timer"

if [ "$SHOW_TIME" = "1" ]; then
  if [ ! -f "$TIMER_DST" ]; then
    echo "ERROR: timer file not installed: $TIMER_DST" >&2
    echo "Run $0 --install first." >&2
    exit 1
  fi
  echo "Schedule (from $TIMER_DST):"
  grep -E '^OnCalendar=' "$TIMER_DST" | sed 's/^/  /'
  echo
  systemctl --user list-timers auto-new-day-sweep.timer --no-pager 2>/dev/null || true
  exit 0
fi

if [ -n "$SET_TIME" ]; then
  if ! printf '%s' "$SET_TIME" | grep -qE '^([01][0-9]|2[0-3]):[0-5][0-9]$'; then
    echo "ERROR: invalid HH:MM: $SET_TIME (expected 00:00..23:59)" >&2
    exit 1
  fi
  new_line="OnCalendar=Mon..Fri *-*-* ${SET_TIME}:00${AUTO_NEW_DAY_TZ:+ $AUTO_NEW_DAY_TZ}"
  changed=0
  for f in "$TIMER_DST" "$TIMER_SRC"; do
    if [ ! -f "$f" ]; then
      echo "warning: $f does not exist; skipping" >&2
      continue
    fi
    if ! grep -qE '^OnCalendar=' "$f"; then
      echo "warning: no OnCalendar= line in $f; skipping" >&2
      continue
    fi
    sed -i -E "s|^OnCalendar=.*|${new_line}|" "$f"
    echo "==> updated $f"
    changed=1
  done
  if [ "$changed" = "0" ]; then
    echo "ERROR: no timer files updated" >&2
    exit 1
  fi
  # Bump the Persistent stamp to now so e.g. changing the time at 10:00 to
  # "09:00" does not immediately fire today's missed-09:00 catch-up.
  stamp="$HOME/.local/share/systemd/timers/stamp-auto-new-day-sweep.timer"
  mkdir -p "$(dirname "$stamp")" 2>/dev/null || true
  touch "$stamp" 2>/dev/null || true
  systemctl --user daemon-reload
  systemctl --user restart auto-new-day-sweep.timer 2>/dev/null || true
  echo "==> next fire:"
  systemctl --user list-timers auto-new-day-sweep.timer --no-pager
  exit 0
fi

# --- session + log paths ---
SESSION="${AUTO_NEW_DAY_SESSION:-AUTO-new-day}"
[ "$DRY_RUN" = "1" ] && SESSION="$SESSION-dryrun"
LOG_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/auto-new-day-sweep"
SWEEP_LOG="$LOG_DIR/sweep.log"
[ "$DRY_RUN" = "1" ] && SWEEP_LOG="$LOG_DIR/sweep-dryrun.log"
STATE_DIR="${AUTO_NEW_DAY_STATE_DIR:-$HOME/.local/state/auto-new-day}"
LOCK_FILE="$STATE_DIR/.sweep.lock"
SCRIPTS_DIR="$(cd "$(dirname "$0")" && pwd)"
SESSION_ID=$(cat /proc/sys/kernel/random/uuid)
STATUS_FILE="$LOG_DIR/runs/$SESSION_ID.json"
mkdir -p "$LOG_DIR/runs" "$STATE_DIR/dispatch" "$STATE_DIR/done"

[ "$DRY_RUN" = "1" ] && log "DRY RUN: tmux session=$SESSION, log=$SWEEP_LOG"
[ "$FORCE" = "1" ]   && log "FORCE: ignoring per-repo dispatch markers"

# 1. Rotate the previous day's sweep log so the user gets a clean scrollback
#    each morning. Keep the last 7 daily rotations; older ones are deleted.
if [ -s "$SWEEP_LOG" ]; then
  mv -f "$SWEEP_LOG" "${SWEEP_LOG}.$(date -r "$SWEEP_LOG" +%F 2>/dev/null || date +%F).old"
fi
ls -1t "${SWEEP_LOG}".*.old 2>/dev/null | tail -n +8 | xargs -r rm -f --
ls -1t "$LOG_DIR"/runs/*.json "$LOG_DIR"/runs/*.env 2>/dev/null | tail -n +61 | xargs -r rm -f --

fail() {
  log "ERROR: $*"
  touch "$STATE_DIR/.sweep-notified"
  if [ -n "${AUTO_NEW_DAY_NOTIFY_CMD:-}" ]; then
    $AUTO_NEW_DAY_NOTIFY_CMD "auto-new-day launcher failed" "$*" || true
  else
    notify-send -u critical -a auto-new-day "auto-new-day launcher failed" "$*" 2>/dev/null || true
  fi
  exit 1
}

# 2. tmux and flock are all the launcher needs; run-sweep.sh preflights the rest
#    and reports failures in the pane, the day's report and a notification.
for bin in tmux flock; do
  command -v "$bin" >/dev/null 2>&1 || fail "missing required binary: $bin (PATH=$PATH)"
done

# 3. The sweep lock lives as long as the sweep: run-sweep.sh holds it until the
#    headless run ends. Never unlink it, or a second launcher locks a new inode.
#    The launcher holds it only while it replaces the session, and keeps fd 9
#    away from tmux and the terminal so they never pin it.
exec 9>>"$LOCK_FILE"
flock -n 9 || fail "a sweep is already running (lock: $LOCK_FILE); not starting another"

# 4. Safe kill of the previous AUTO-new-day session. If yesterday's session
#    still has non-sweep windows (a manual mid-day re-run, or an ad-hoc
#    window the operator opened in it), DON'T destroy them; rename the
#    session aside so the user can `tmux attach -t AUTO-new-day-prev-<weekday>`
#    later. Today's sweep then gets a clean session.
if tmux has-session -t "$SESSION" 2>/dev/null 9>&-; then
  non_sweep=$(tmux list-windows -t "$SESSION" -F '#{window_name}' 2>/dev/null 9>&- | grep -vxE 'sweep|placeholder' | wc -l | tr -d ' ')
  if [ "${non_sweep:-0}" -gt 0 ]; then
    archive="${SESSION}-prev-$(date +%A-%H%M | tr 'A-Z' 'a-z')"
    log "previous $SESSION has $non_sweep non-sweep window(s); renaming to $archive"
    tmux rename-session -t "$SESSION" "$archive" 9>&- || true
  else
    log "killing stale $SESSION (no in-flight work)"
    tmux kill-session -t "$SESSION" 2>/dev/null 9>&- || true
  fi
fi

SLASH_CMD="${AUTO_NEW_DAY_SLASH:-/auto-new-day:new-day}"
[ "$DRY_RUN" = "1" ] && SLASH_CMD="$SLASH_CMD --dry-run"
[ "$FORCE" = "1" ]   && SLASH_CMD="$SLASH_CMD --force"
EXPECT_REPORT=(--expect-report)
[ "$DRY_RUN" = "1" ] && EXPECT_REPORT=()
if [ -n "$DATE_PHRASE" ]; then
  RESOLVED_DATE=$("$SCRIPTS_DIR/resolve-date.sh" $DATE_PHRASE) \
    || fail "bad date phrase: $DATE_PHRASE"
  SLASH_CMD="$SLASH_CMD --date $RESOLVED_DATE"
  EXPECT_REPORT=()
  log "date replay requested: $DATE_PHRASE -> $RESOLVED_DATE"
fi

# 5. The pane runs run-sweep.sh directly (no typed keys). tmux panes take their
#    environment from the tmux server, which may predate this unit, so PATH and
#    every AUTO_NEW_DAY_* variable go through an env file the pane sources.
ENV_FILE="$LOG_DIR/runs/$SESSION_ID.env"
{
  printf 'export PATH=%q\n' "$PATH"
  while IFS='=' read -r name _; do
    printf 'export %s=%q\n' "$name" "${!name}"
  done < <(env | grep -E '^AUTO_NEW_DAY_[A-Z_]*=')
} >"$ENV_FILE"
pane_cmd=$(printf '. %q && exec ' "$ENV_FILE"; printf '%q ' "$SCRIPTS_DIR/run-sweep.sh" --session-id "$SESSION_ID" --status-file "$STATUS_FILE" "${EXPECT_REPORT[@]}" -- "$SLASH_CMD")

log "creating tmux session $SESSION (session id $SESSION_ID); piping pane to $SWEEP_LOG"
SWEEP_PANE=$(tmux new-session -d -P -F '#{pane_id}' -s "$SESSION" -c "${AUTO_NEW_DAY_WORKING_ROOT:-$PWD}" -n sweep "$pane_cmd" 2>&1 9>&-) \
  || fail "tmux new-session $SESSION failed: $SWEEP_PANE"
tmux set-option -t "$SWEEP_PANE" remain-on-exit on >/dev/null 2>&1 9>&- || true
tmux pipe-pane -t "$SWEEP_PANE" -o "cat >> '$SWEEP_LOG'" 9>&- \
  || fail "tmux pipe-pane to $SWEEP_LOG failed"
exec 9>&-

sleep 1
[ "$(tmux display-message -p -t "$SWEEP_PANE" '#{pane_dead}' 2>/dev/null)" = "0" ] \
  || fail "sweep pane $SWEEP_PANE died on start; see $SWEEP_LOG"

# 6. Attach a terminal only when there is a display. Without one the sweep still
#    runs; the operator attaches later.
term=${TERMINAL:-}
if [ -z "$term" ] || ! command -v "$term" >/dev/null 2>&1; then
  for cand in kitty st alacritty foot wezterm xterm; do
    if command -v "$cand" >/dev/null 2>&1; then term="$cand"; break; fi
  done
fi
if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
  log "no DISPLAY/WAYLAND_DISPLAY; sweep runs without a terminal. Attach with: tmux attach -t $SESSION"
elif [ -z "$term" ]; then
  log "no terminal found; sweep runs without one. Attach with: tmux attach -t $SESSION"
else
  log "launching $term attached to $SESSION"
  case "$(basename "$term")" in
    kitty) setsid "$term" --title "auto-new-day-sweep" tmux attach -t "$SESSION" </dev/null >/dev/null 2>&1 & ;;
    *) setsid "$term" -e tmux attach -t "$SESSION" </dev/null >/dev/null 2>&1 & ;;
  esac
  disown 2>/dev/null || true
fi

# 7. Under systemd (INVOCATION_ID set) or with AUTO_NEW_DAY_WAIT=1, wait for the
#    sweep and exit with its result so the unit's status and OnFailure= are real.
[ -n "${INVOCATION_ID:-}" ] || [ "${AUTO_NEW_DAY_WAIT:-0}" = "1" ] || exit 0
log "waiting for the sweep to finish (status: $STATUS_FILE)"
while [ ! -s "$STATUS_FILE" ]; do
  if [ "$(tmux display-message -p -t "$SWEEP_PANE" '#{pane_dead}' 2>/dev/null)" != "0" ]; then
    [ -s "$STATUS_FILE" ] && break
    log "ERROR: sweep pane $SWEEP_PANE is gone and wrote no status"
    exit 1
  fi
  sleep "${AUTO_NEW_DAY_WAIT_POLL_SEC:-15}"
done
if jq -e '.ok' "$STATUS_FILE" >/dev/null 2>&1; then
  log "sweep finished OK"
  exit 0
fi
log "ERROR: sweep failed: $(jq -r '.reason' "$STATUS_FILE" 2>/dev/null)"
exit 1
