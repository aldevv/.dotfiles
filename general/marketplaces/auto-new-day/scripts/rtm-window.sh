#!/usr/bin/env bash
# rtm-window.sh
# Build (or replace) one parked tmux window (ready-to-merge or follow-up).
#
# Three shapes, selected by --status:
#   merged   -> left pane: a claude session cd'd to the repo; right pane: a pager
#               (less) showing the ticket description under a big "MERGED!" banner.
#               Use after the sweep auto-merged an approved PR (guards.merge opt-in).
#   parked   -> left pane: a plain login shell parked on the PR branch; right pane:
#               the same pager under a "READY TO MERGE" banner. The default when
#               guards.merge is blocked (sweep did not merge).
#   followup / inreview: the right/bottom page is the --body-file itself (no banner),
#               shaped as a run-and-verify section, then ---, then the ticket title and
#               full description; opened in nvim (auto-reloads) when present, else less.
#   followup -> left pane: a claude session on the branch (--dangerously-skip-
#               permissions, seeded with the body) that drives the item end to end on
#               its own and stops only before push / PR create / merge, then reports;
#               right pane: a pager under a "NEEDS
#               YOU" banner with the ticket summary + recommended actions, and, when
#               --review-diff is given, a Hunk pane below it on those local changes.
#               Use for an own-work item already worked by a prior sweep (skip/resume)
#               so the operator sees what to do, in a window not chat.
#   inreview -> same layout as followup; the claude session checks open threads against
#               the code, fixes gaps locally, drafts the next comment, then waits (never
#               pushes or posts). Used for an own open PR with nothing actionable
#               (or already worked by a prior sweep) so every open PR has a window.
#   skill    -> left pane: an UNGUARDED claude session cd'd to --repo-dir running the
#               --skill slash command (e.g. "/my-prs"); right pane: a pager under a
#               "READY TO MERGE" banner listing the approved PRs (the --body-file).
#               No write guards: this is the operator's own session, so it may merge
#               or cut releases on command. Used for the ready-to-merge bucket when
#               the profile sets bucket_skills["ready-to-merge"] — ONE session for
#               all approved PRs, replacing the per-PR merged/parked windows and the
#               auto-merge path.
#
# The pager body is read from --body-file (ticket id/title/url/description, caller
# supplies it). This script only prepends the banner + a status line and opens it.
#
# Usage:
#   rtm-window.sh --session <s> --window <w> --repo-dir <d> --body-file <f> \
#                 --status <merged|parked|followup|inreview|skill> [--branch <b>] \
#                 [--merged-by <login>] [--merged-at <iso>] [--out-dir <dir>] \
#                 [--skill "<slash-invocation>"] [--date-dir <dir>]
#
# Claude panes (every shape but parked) launch through tmux-dispatch.sh with a
# bootstrap-window.sh pane: AUTO env exported (so the gate hooks apply), trust
# gate, bucket_models model (status / followup / ready-to-merge), stall watchdog.
# The item stem is <body-file minus .body.md> (or dispatch/<shape>-<window>); a
# <stem>.blocked.md with a reason: line already on disk means claude is not launched.
# --date-dir defaults to $AUTO_NEW_DAY_DATE_DIR, else the body file's dispatch/ parent.
#
# Dedupes by window name (replaces an existing same-named window so a re-run
# reflects current state). Exits 0 on success, 1 on bad args / tmux failure.

set -u

SESSION="" WINDOW="" REPO_DIR="" BODY_FILE="" STATUS="" BRANCH=""
MERGED_BY="" MERGED_AT="" OUT_DIR="" REVIEW_DIFF="" SKILL="" DATE_DIR=""
while [ $# -gt 0 ]; do
  case "$1" in
    --session)     SESSION="${2:-}";     shift 2 ;;
    --window)      WINDOW="${2:-}";      shift 2 ;;
    --repo-dir)    REPO_DIR="${2:-}";    shift 2 ;;
    --body-file)   BODY_FILE="${2:-}";   shift 2 ;;
    --status)      STATUS="${2:-}";      shift 2 ;;
    --branch)      BRANCH="${2:-}";      shift 2 ;;
    --merged-by)   MERGED_BY="${2:-}";   shift 2 ;;
    --merged-at)   MERGED_AT="${2:-}";   shift 2 ;;
    --out-dir)     OUT_DIR="${2:-}";     shift 2 ;;
    --review-diff) REVIEW_DIFF="${2:-}"; shift 2 ;;
    --skill)       SKILL="${2:-}";       shift 2 ;;
    --date-dir)    DATE_DIR="${2:-}";    shift 2 ;;
    *) echo "rtm-window.sh: unknown arg: $1" >&2; exit 1 ;;
  esac
done
for v in SESSION WINDOW REPO_DIR BODY_FILE STATUS; do
  [ -n "${!v}" ] || { echo "rtm-window.sh: --${v,,} required" >&2; exit 1; }
done
[ "$STATUS" = "skill" ] && [ -z "$SKILL" ] && { echo "rtm-window.sh: --skill required when --status skill" >&2; exit 1; }
[ -f "$BODY_FILE" ] || { echo "rtm-window.sh: body-file not found: $BODY_FILE" >&2; exit 1; }
command -v tmux >/dev/null 2>&1 || { echo "rtm-window.sh: tmux missing" >&2; exit 1; }

OUT_DIR="${OUT_DIR:-$(dirname "$BODY_FILE")}"
mkdir -p "$OUT_DIR"
PAGER_FILE="$OUT_DIR/$WINDOW.page.txt"

banner_merged() {
  cat <<'BANNER'
 ███╗   ███╗███████╗██████╗  ██████╗ ███████╗██████╗ ██╗
 ████╗ ████║██╔════╝██╔══██╗██╔════╝ ██╔════╝██╔══██╗██║
 ██╔████╔██║█████╗  ██████╔╝██║  ███╗█████╗  ██║  ██║██║
 ██║╚██╔╝██║██╔══╝  ██╔══██╗██║   ██║██╔══╝  ██║  ██║╚═╝
 ██║ ╚═╝ ██║███████╗██║  ██║╚██████╔╝███████╗██████╔╝██╗
 ╚═╝     ╚═╝╚══════╝╚═╝  ╚═╝ ╚═════╝ ╚══════╝╚═════╝ ╚═╝
BANNER
}
banner_ready() {
  cat <<'BANNER'
 ██████╗ ███████╗ █████╗ ██████╗ ██╗   ██╗  ████████╗ ██████╗
 ██╔══██╗██╔════╝██╔══██╗██╔══██╗╚██╗ ██╔╝  ╚══██╔══╝██╔═══██╗
 ██████╔╝█████╗  ███████║██║  ██║ ╚████╔╝      ██║   ██║   ██║
 ██╔══██╗██╔══╝  ██╔══██║██║  ██║  ╚██╔╝       ██║   ██║   ██║
 ██║  ██║███████╗██║  ██║██████╔╝   ██║        ██║   ╚██████╔╝
 ╚═╝  ╚═╝╚══════╝╚═╝  ╚═╝╚═════╝    ╚═╝        ╚═╝    ╚═════╝
                         M E R G E
BANNER
}
banner_action() {
  cat <<'BANNER'
 ███╗   ██╗███████╗███████╗██████╗ ███████╗    ██╗   ██╗ ██████╗ ██╗   ██╗
 ████╗  ██║██╔════╝██╔════╝██╔══██╗██╔════╝    ╚██╗ ██╔╝██╔═══██╗██║   ██║
 ██╔██╗ ██║█████╗  █████╗  ██║  ██║███████╗     ╚████╔╝ ██║   ██║██║   ██║
 ██║╚██╗██║██╔══╝  ██╔══╝  ██║  ██║╚════██║      ╚██╔╝  ██║   ██║██║   ██║
 ██║ ╚████║███████╗███████╗██████╔╝███████║       ██║   ╚██████╔╝╚██████╔╝
 ╚═╝  ╚═══╝╚══════╝╚══════╝╚═════╝ ╚══════╝       ╚═╝    ╚═════╝  ╚═════╝
BANNER
}

{
  if [ "$STATUS" = "merged" ]; then
    banner_merged
    echo
    echo "  Auto-merged by the morning sweep."
    [ -n "$MERGED_BY" ] && echo "  merged by: $MERGED_BY"
    [ -n "$MERGED_AT" ] && echo "  merged at: $MERGED_AT"
  elif [ "$STATUS" = "followup" ]; then
    banner_action
    echo
    echo "  Already worked in a prior sweep. Nothing was re-dispatched."
    echo "  Read the current state + recommended actions below, then act."
    [ -n "$BRANCH" ] && echo "  branch: $BRANCH"
  elif [ "$STATUS" = "inreview" ]; then
    :  # inreview pages the body file directly, no banner
  elif [ "$STATUS" = "skill" ]; then
    banner_ready
    echo
    echo "  Approved by an approver. The sweep did NOT merge."
    echo "  A claude session running $SKILL is in the left pane — merge from there."
  else
    banner_ready
    echo
    echo "  Approved by an approver. The sweep did NOT merge (parked for you)."
    [ -n "$BRANCH" ] && echo "  branch: $BRANCH"
  fi
  echo
  echo "======================================================================"
  echo
  cat "$BODY_FILE"
} > "$PAGER_FILE"

SCRIPTS_DIR="$(CDPATH= cd "$(dirname "$0")" && pwd)"

# Archive a prior-day session of this name (rename it with its creation date
# postfix) so a new calendar day starts fresh instead of piling onto yesterday's
# windows. No-op for a same-day session, so the same-named-window replace below
# still targets today's live session.
"$SCRIPTS_DIR/archive-prior-session.sh" "$SESSION" >/dev/null 2>&1 || true

# Replace any existing same-named window so a re-run reflects current state.
if tmux has-session -t "=$SESSION" 2>/dev/null \
   && tmux list-windows -t "=$SESSION" -F '#{window_name}' | grep -qx "$WINDOW"; then
  tmux kill-window -t "=$SESSION:=$WINDOW" 2>/dev/null || true
fi

# followup / inreview: the body file IS the page (run-and-verify, then the ticket),
# opened directly so the left pane's updates to it show up live.
PAGE="$PAGER_FILE"
if [ "$STATUS" = "followup" ] || [ "$STATUS" = "inreview" ]; then
  PAGE="$BODY_FILE"
fi
if command -v nvim >/dev/null 2>&1; then
  PAGER_CMD="nvim -R -c 'setlocal ft=markdown wrap linebreak autoread' -c 'lua vim.fn.timer_start(3000, function() vim.cmd([[silent! checktime]]) end, {[\"repeat\"] = -1})' '$PAGE'"
else
  PAGER_CMD="less -R '$PAGE'"
fi
STATUS_SIDE="${BODY_FILE%.body.md}.status.md"
READ_SIDE=""
[ -f "$STATUS_SIDE" ] && READ_SIDE=" The sweep status table and recommended actions are in $STATUS_SIDE."
# Claude Code's away recap prints after the closing block, so the block would not be the last thing on screen.
NO_RECAP="--settings '{\"awaySummaryEnabled\":false}'"
END_NOTE=" Your only report is the closing block from ~/.claude/skills/report/references/format.md (own-work kind; layout in format-example.md next to it), printed once, ending with the Merge: line from ~/.claude/skills/report/scripts/merge-state.sh and then the PR link(s). On a later answer that changes the merge state, end with just the fresh Merge: line."
VERIFY_NOTE="$READ_SIDE$END_NOTE Keep the run-and-verify page at $BODY_FILE current: whenever you commit or verify something, rewrite its How to run and verify section (where, setup, the exact commands with an expect line holding what you actually saw, how to see the old behavior on the base commit, what is not verified and why) and leave everything from the --- line down untouched."

# Left pane: LEFT for a plain pane, else PRE + INVOKE for a claude pane.
LEFT="" PRE="" INVOKE="" STATUS_NOTE=""
if [ "$STATUS" = "merged" ]; then
  # A bare claude session, cd'd to the repo. No auto prompt (idle, ready for you).
  PRE="cd '$REPO_DIR'; clear; echo 'ready-to-merge: $WINDOW, PR merged. right pane has the ticket + MERGED banner.'; "
  INVOKE="$NO_RECAP"
elif [ "$STATUS" = "followup" ]; then
  # A claude session on the branch that finishes the item autonomously (no
  # questions to the operator) and stops only before push / PR create / merge,
  # which stay the operator's call. The seed must contain no single quotes.
  CO=""
  [ -n "$BRANCH" ] && CO="git checkout '$BRANCH' 2>/dev/null; "
  SEED="Follow-up window for $WINDOW. Read $BODY_FILE for the ticket and how to verify it${READ_SIDE:+ (status and recommended actions: $STATUS_SIDE)}; local changes are in the Hunk pane to your right. Work autonomously end to end and do not ask me anything or wait for my approval: pull the live PR state with gh (reviews, CI, merge state, open threads) instead of trusting the body file. When a PR exists: Check how long the PR has been open (gh pr view --json createdAt). Open more than 7 days is a flag, not a rule, that work outside this repo may be missing: read the ticket and its comments, the reviewer threads, and every PR linked to the ticket in other repos, then say which outside work is needed, which is done (merged), and which is missing, and whether that explains why the PR is still open. If no outside work is needed, leave it out of the report entirely: no section, no line saying there is none. Whether missing outside work must land before this PR merges or can follow in a later ticket is my decision, not yours: never call it non-blocking or settle it. List each as a Decide item in the closing block (Calls I made and Your move): the work, what users get if this PR merges without it, the options. Then re-read the ticket and its comments, resolve open questions yourself (which repo or connector the customer runs, whether another PR already covers it), run the live checks, tests, lint, and the pre-PR review skills, fix what they find, and commit locally. Stop only before git push, gh pr create, and gh pr merge.$VERIFY_NOTE"
  PRE="cd '$REPO_DIR'; ${CO}clear; "
  INVOKE="$NO_RECAP '$SEED'"
elif [ "$STATUS" = "inreview" ]; then
  # A claude session on the PR branch that does the safe local work, drafts the next step, then waits.
  # The seed must contain no single quotes.
  CO=""
  [ -n "$BRANCH" ] && CO="git checkout '$BRANCH' 2>/dev/null; "
  SEED="In-review window for $WINDOW. Read $BODY_FILE, then work through this PR on your own without asking me anything: 1) Pull the live state with gh: reviews, CI, merge state, every unresolved non-outdated review thread. Check how long the PR has been open (gh pr view --json createdAt). Open more than 7 days is a flag, not a rule, that work outside this repo may be missing: read the ticket and its comments, the reviewer threads, and every PR linked to the ticket in other repos, then say which outside work is needed, which is done (merged), and which is missing, and whether that explains why the PR is still open. If no outside work is needed, leave it out of the report entirely: no section, no line saying there is none. Whether missing outside work must land before this PR merges or can follow in a later ticket is my decision, not yours: never call it non-blocking or settle it. List each as a Decide item in the closing block (Calls I made and Your move): the work, what users get if this PR merges without it, the options. 2) For each open thread, quote the reviewer ask and my last reply, then check the code at HEAD: if my reply promised a change that is not in the code, or the ask is still unaddressed, fix it, run the tests and lint, and commit locally. 3) Flag stale blockers in plain words, for example a bot CHANGES_REQUESTED that a later bot run superseded, a failing check that is an infra flake (rerun it with gh run rerun --failed), or a conflict with the base branch (merge it locally and resolve). 4) Draft, never post, replies only to threads that still need a real answer (a reviewer question, a partial fix, or pushback) using the add-comment skill in draft-only mode. Never draft a top-level re-review ping or a recap of what changed: reviewers see new commits themselves. If no thread needs a reply, draft nothing. Never push, post, resolve threads, or merge; those stay my call. Reviews can land after this window starts (a pending review stays invisible until it is submitted), so before answering any later question here about comments, threads, approvals, or merge readiness, re-pull the live state with the show-comments skill; never answer from the opening snapshot.$VERIFY_NOTE Then wait for me."
  PRE="cd '$REPO_DIR'; ${CO}clear; "
  INVOKE="$NO_RECAP '$SEED'"
elif [ "$STATUS" = "skill" ]; then
  # The operator's merge cockpit (e.g. /my-prs). No gh shim, but the gate hook
  # holds merge / release / push / ticket moves until the operator types an approval here.
  WAIT_NOTE="Ready-to-merge window opened by the morning sweep. List what is ready, then wait. Never merge a PR, cut or edit a release, push, or move or reassign a ticket on your own: do each only after I type that exact action in this window (for example merge it, or release it). A gate hook blocks those commands until I do; never try to get around it."
  PRE="cd '$REPO_DIR'; clear; "
  INVOKE="$NO_RECAP --append-system-prompt '$WAIT_NOTE' '$SKILL'"
else
  CO=""
  [ -n "$BRANCH" ] && CO="git checkout '$BRANCH' 2>/dev/null; "
  LEFT="cd '$REPO_DIR'; ${CO}exec \"\$SHELL\" -l"
fi

if [ -z "$DATE_DIR" ]; then
  DATE_DIR="${AUTO_NEW_DAY_DATE_DIR:-}"
fi
if [ -z "$DATE_DIR" ]; then
  body_dir=$(CDPATH= cd "$(dirname "$BODY_FILE")" && pwd)
  if [ "$(basename "$body_dir")" = dispatch ]; then DATE_DIR=$(dirname "$body_dir"); else DATE_DIR="$OUT_DIR"; fi
fi
case "$STATUS" in
  inreview) BUCKET_KEY=status ;;
  followup) BUCKET_KEY=followup ;;
  *)        BUCKET_KEY=ready-to-merge ;;
esac
if [ "$STATUS" = skill ]; then
  ITEM_PREFIX="$DATE_DIR/dispatch/ready-to-merge"
elif [ "${BODY_FILE%.body.md}" != "$BODY_FILE" ] && [ "$(basename "$(dirname "$BODY_FILE")")" = dispatch ]; then
  ITEM_PREFIX="${BODY_FILE%.body.md}"
else
  ITEM_PREFIX="$DATE_DIR/dispatch/$STATUS-${WINDOW//[^A-Za-z0-9._-]/-}"
fi
BLOCKED_MD="$ITEM_PREFIX.blocked.md"
if [ "$STATUS" != parked ] && grep -qs '^reason:' "$BLOCKED_MD"; then
  LEFT="cd '$REPO_DIR'; echo 'auto-new-day: claude not launched, blocked: $BLOCKED_MD (delete it and re-run to relaunch)'; exec \"\$SHELL\" -l"
  STATUS_NOTE="blocked: $BLOCKED_MD"
fi

# $1=env var name; prints `export NAME='value'; ` when set, so the pane gets it even
# when the tmux server was started without it.
export_if_set() { [ -n "${!1:-}" ] && printf "export %s='%s'; " "$1" "${!1}"; return 0; }

# Prints the active profile path (same order as the engine skill), or nothing.
profile_path() {
  local p
  for p in "${AUTO_NEW_DAY_PROFILE:-}" "$HOME/.config/auto-new-day/profile.json" "$SCRIPTS_DIR/../profiles/default.json"; do
    [ -n "$p" ] && [ -f "$p" ] && { echo "$p"; return; }
  done
}

if [ -n "${LEFT:-}" ]; then
  if tmux has-session -t "=$SESSION" 2>/dev/null; then
    tmux new-window -t "=$SESSION:" -n "$WINDOW" -c "$REPO_DIR" "$LEFT" || { echo "rtm-window.sh: new-window failed" >&2; exit 1; }
  else
    tmux new-session -d -s "$SESSION" -n "$WINDOW" -c "$REPO_DIR" "$LEFT" || { echo "rtm-window.sh: new-session failed" >&2; exit 1; }
  fi
else
  model=""
  profile=$(profile_path)
  [ -n "$profile" ] && model=$(jq -r --arg b "$BUCKET_KEY" '.bucket_models[$b] // empty' "$profile" 2>/dev/null || true)
  CLAUDE="claude --dangerously-skip-permissions"
  [[ "$model" =~ ^[][A-Za-z0-9._:-]+$ ]] && CLAUDE="$CLAUDE --model $model"
  work_root=$(cd "${WORK:-$HOME/work}" 2>/dev/null && pwd -P) || work_root=""
  case "$(cd "$REPO_DIR" 2>/dev/null && pwd -P)" in
    "$work_root"/*) [ -n "$work_root" ] && CLAUDE="$CLAUDE --add-dir '$work_root'" ;;
  esac
  BOOT_REPO="--repo-dir '$REPO_DIR' "
  [ "$STATUS" = skill ] && BOOT_REPO=""
  ENV_EXPORTS="$(export_if_set AUTO_NEW_DAY_STATE_DIR)$(export_if_set AUTO_NEW_DAY_PROFILE)"
  BOOT="${ENV_EXPORTS}${PRE}exec '$SCRIPTS_DIR/bootstrap-window.sh' --date-dir '$DATE_DIR' --profile review ${BOOT_REPO}--bucket '$BUCKET_KEY' --item-prefix '$ITEM_PREFIX' --final-cwd '$REPO_DIR'"
  out=$("$SCRIPTS_DIR/tmux-dispatch.sh" "$SESSION" "$WINDOW" "$REPO_DIR" "$BOOT" "$CLAUDE $INVOKE")
  case "$out" in
    spawned) ;;
    blocked*) STATUS_NOTE="$out" ;;
    *) echo "rtm-window.sh: tmux-dispatch: $out" >&2; exit 1 ;;
  esac
fi

MAIN_PANE=$(tmux list-panes -t "=$SESSION:=$WINDOW" -F '#{pane_id}' | head -1)
if [ "$STATUS" = "followup" ] || [ "$STATUS" = "inreview" ]; then
  # claude top-left; the "NEEDS YOU" pager below it (twice the normal 20% pager, so
  # -p 40); Hunk (reviews) as a full-height right column.
  if [ -n "$REVIEW_DIFF" ]; then
    tmux split-window -h -p 55 -t "$MAIN_PANE" -c "$REPO_DIR" "hunk diff '$REVIEW_DIFF' --exclude-untracked || exec \"\$SHELL\" -l" \
      || { echo "rtm-window.sh: split-window (hunk) failed" >&2; exit 1; }
  fi
  tmux split-window -v -p 40 -t "$MAIN_PANE" -c "$REPO_DIR" "$PAGER_CMD" \
    || { echo "rtm-window.sh: split-window (pager) failed" >&2; exit 1; }
else
  # merged / parked: pager on the right (original layout).
  tmux split-window -h -t "=$SESSION:=$WINDOW" -c "$REPO_DIR" "less -R '$PAGER_FILE'" \
    || { echo "rtm-window.sh: split-window (pager) failed" >&2; exit 1; }
fi
tmux select-pane -t "$MAIN_PANE" 2>/dev/null || true

"$SCRIPTS_DIR/pr-age-tag.sh" "=$SESSION:=$WINDOW"

echo "rtm-window: $STATUS $SESSION:$WINDOW${STATUS_NOTE:+ ($STATUS_NOTE)}"
