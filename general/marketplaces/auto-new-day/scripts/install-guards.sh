#!/usr/bin/env bash
# Install per-window mechanical guards for an auto-new-day dispatched session.
# Creates `lib.sh`, a `hooks/pre-push` hook and (optionally) a `bin/gh`
# write-shim inside the given guards directory. Idempotent.
#
# Usage:
#   install-guards.sh <guards-dir> [--with-gh-shim]
#
# Without --with-gh-shim: only the pre-push hook is installed (review windows).
# With --with-gh-shim: the pre-push hook AND a gh write-shim (own-work windows).
#
# Who may lift a block:
#   - A claude session in an AUTO window (CLAUDECODE=1 and $AUTO_NEW_DAY_DATE_DIR
#     set, $AUTO_NEW_DAY_SWEEP=1, or a tmux session named AUTO-*): only an operator
#     approval token, <state_dir>/approvals/<session_id>.<action>.json, written by
#     the plugin's UserPromptSubmit hook when the operator types e.g. "push it".
#     AUTO_NEW_DAY_APPROVED=1 is ignored there.
#   - Anyone else (the operator's own shell): AUTO_NEW_DAY_APPROVED=1 per call.
#
# Push gate: inside a dispatched window ($AUTO_NEW_DAY_DATE_DIR set), `git push`
# and `gh pr create` also need a passing checklist for the exact commit:
#   $AUTO_NEW_DAY_DATE_DIR/dispatch/<$AUTO_NEW_DAY_TICKET>.checklist.json
#   {"head": "<full sha>", "items": [{"name": "...", "pass": true, "evidence": "..."}],
#    "operator_approved": "<verbatim operator words, or empty>"}
# Without $AUTO_NEW_DAY_TICKET, any checklist in that dir whose head matches.

set -u

die() {
  echo "install-guards.sh: $*" >&2
  exit 1
}

GUARDS_DIR=${1:-}
WITH_SHIM=0
case "${2:-}" in
  --with-gh-shim) WITH_SHIM=1 ;;
  "") ;;
  *) die "unknown arg: $2 (try --with-gh-shim)" ;;
esac
[ -n "$GUARDS_DIR" ] || die "need <guards-dir> as first arg"

mkdir -p "$GUARDS_DIR/hooks"

cat >"$GUARDS_DIR/lib.sh" <<'LIB'
# Sourced by the auto-new-day pre-push hook and gh shim.

in_auto_window() {
  [ -n "${AUTO_NEW_DAY_DATE_DIR:-}" ] && return 0
  [ "${AUTO_NEW_DAY_SWEEP:-}" = "1" ] && return 0
  [ -n "${TMUX:-}" ] || return 1
  case "$(tmux display -p '#{session_name}' 2>/dev/null)" in
    AUTO-*) return 0 ;;
  esac
  return 1
}

# $1=action (push|post|merge|release); true when the operator approved it in this claude session.
approval_ok() {
  local action=$1 sd dir now f expires pattern
  sd=${AUTO_NEW_DAY_STATE_DIR:-}
  [ -n "$sd" ] || sd=$(dirname "$(dirname "${AUTO_NEW_DAY_DATE_DIR%/}")")
  dir="$sd/approvals"
  now=$(date +%s)
  pattern="*.$action.json"
  [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] && pattern="$CLAUDE_CODE_SESSION_ID.$action.json"
  for f in "$dir"/$pattern; do
    [ -f "$f" ] || continue
    expires=$(jq -r --arg a "$action" 'if .action == $a then (.expires // 0) else 0 end' "$f" 2>/dev/null)
    [ "${expires:-0}" -gt "$now" ] 2>/dev/null && return 0
  done
  return 1
}

# $1=action, $2=what (for the audit line); true when the write may run.
allow_write() {
  local action=$1 what=$2
  if [ "${CLAUDECODE:-}" = "1" ] && in_auto_window; then
    if approval_ok "$action"; then
      echo "auto-new-day guard: operator approval token accepted for $action ($what)" >&2
      return 0
    fi
    echo "auto-new-day guard: $what needs the operator to type 'approve $action' in this claude window (AUTO_NEW_DAY_APPROVED is ignored here)" >&2
    return 1
  fi
  if [ "${AUTO_NEW_DAY_APPROVED:-}" = "1" ]; then
    echo "auto-new-day guard: override accepted (AUTO_NEW_DAY_APPROVED=1) for $what" >&2
    return 0
  fi
  echo "auto-new-day guard: $what forbidden here (set AUTO_NEW_DAY_APPROVED=1 to override from your own shell)" >&2
  return 1
}

# $1=commit sha being pushed / PR'd; $2="push" to also require the commit not be on a remote yet.
checklist_ok() {
  local sha=$1 mode=${2:-} dir f failed
  [ -n "${AUTO_NEW_DAY_DATE_DIR:-}" ] || return 0
  command -v jq >/dev/null || {
    echo "jq not found, push gate cannot verify the checklist"
    return 1
  }
  dir="$AUTO_NEW_DAY_DATE_DIR/dispatch"
  if [ -n "${AUTO_NEW_DAY_TICKET:-}" ]; then
    f="$dir/$AUTO_NEW_DAY_TICKET.checklist.json"
  else
    f=$(grep -l "\"$sha\"" "$dir"/*.checklist.json 2>/dev/null | head -1)
  fi
  [ -n "$f" ] && [ -f "$f" ] || {
    echo "no checklist file (${f:-$dir/*.checklist.json}); write it for $sha first"
    return 1
  }
  [ "$(jq -r '.head // ""' "$f")" = "$sha" ] || {
    echo "checklist head $(jq -r '.head // "none"' "$f") is not the commit being pushed ($sha); re-run the checklist"
    return 1
  }
  if [ "$mode" = "push" ] && git branch -r --contains "$sha" 2>/dev/null | grep -q .; then
    echo "commit $sha is already on a remote branch, nothing new to push"
    return 1
  fi
  if [ -n "$(jq -r '.operator_approved // ""' "$f")" ]; then
    echo "push gate: operator approval recorded in $f" >&2
    return 0
  fi
  failed=$(jq -r 'if ((.items // []) | length) == 0 then "checklist has no items" else ([.items[] | select(.pass != true) | .name] | join(", ")) end' "$f")
  [ -z "$failed" ] || {
    echo "checklist items not passing: $failed"
    return 1
  }
  echo "push gate: all checklist items pass in $f" >&2
  return 0
}

# $@=gh api args; true when the graphql call is (or may be) a mutation.
graphql_is_mutation() {
  local arg next="" body="" found=0
  for arg in "$@"; do
    if [ -n "$next" ]; then
      case "$next:$arg" in
        field:query=@*) body+=$(cat "${arg#query=@}" 2>/dev/null) || return 0 ;;
        field:query=*) body+=${arg#query=} ;;
        input:-) return 0 ;;
        input:*) body+=$(cat "$arg" 2>/dev/null) || return 0 ;;
      esac
      [ "$next" = input ] || [[ "$arg" == query=* ]] && found=1
      next=""
      continue
    fi
    case "$arg" in
      -f | -F | --field | --raw-field) next=field ;;
      --input) next=input ;;
      -fquery=* | -Fquery=*)
        body+=${arg#-?query=}
        found=1
        ;;
    esac
  done
  [ "$found" = 1 ] || return 0
  grep -qw mutation <<<"$body"
}
LIB

cat >"$GUARDS_DIR/hooks/pre-push" <<'HOOK'
#!/usr/bin/env bash
. "$(dirname "$(readlink -f "$0")")/../lib.sh"

allow_write push "git push" || exit 1
zero=0000000000000000000000000000000000000000
while read -r _lref lsha _rref _rsha; do
  [ "$lsha" = "$zero" ] && continue
  if ! why=$(checklist_ok "$lsha" push); then
    echo "auto-new-day guard: push blocked by the push gate: $why" >&2
    exit 1
  fi
done
exit 0
HOOK
chmod +x "$GUARDS_DIR/hooks/pre-push"

# gh write-shim: blocks gh writes; reads pass through to the real gh (guards dir stripped off PATH).
if [ "$WITH_SHIM" = "1" ]; then
  mkdir -p "$GUARDS_DIR/bin"
  cat >"$GUARDS_DIR/bin/gh" <<'SHIM'
#!/usr/bin/env bash
. "$(dirname "$(readlink -f "$0")")/../lib.sh"
SUB="${1:-} ${2:-}"

action=""
case "$SUB" in
  "pr create" | "pr update-branch" | "pr edit" | "pr ready" | "pr close" | "pr reopen" | "pr lock" | "pr unlock") action=push ;;
  "pr merge") action=merge ;;
  "release create" | "release edit" | "release delete" | "release upload" | "workflow run") action=release ;;
  "pr comment" | "pr review" | "pr review-delete" \
    | "issue create" | "issue edit" | "issue comment" | "issue close" | "issue reopen" | "issue lock" | "issue unlock" | "issue transfer") action=post ;;
  "secret set" | "secret delete" | "variable set" | "variable delete" | "workflow enable" | "workflow disable" \
    | "ruleset create" | "ruleset edit" | "ruleset delete" | "repo delete" | "repo archive" | "repo rename" | "repo edit" | "issue delete") action=admin ;;
esac

if [ "${1:-}" = "api" ]; then
  api_write=0 api_explicit_get=0 api_next_is_verb=0 is_graphql=0
  for arg in "$@"; do
    case "$arg" in
      -X | --method) api_next_is_verb=1 ;;
      -X* | --method=*)
        verb=${arg#-X}
        verb=${verb#--method=}
        case "$verb" in
          POST | PATCH | DELETE | PUT) api_write=1 ;;
          GET) api_explicit_get=1 ;;
        esac
        api_next_is_verb=0
        ;;
      POST | PATCH | DELETE | PUT)
        [ "$api_next_is_verb" = "1" ] && api_write=1
        api_next_is_verb=0
        ;;
      GET)
        [ "$api_next_is_verb" = "1" ] && api_explicit_get=1
        api_next_is_verb=0
        ;;
      graphql) is_graphql=1 ;;
      -f | --field | -F | --raw-field | --input)
        [ "$api_explicit_get" = "0" ] && api_write=1
        ;;
      *) api_next_is_verb=0 ;;
    esac
  done
  if [ "$is_graphql" = "1" ]; then
    api_write=0
    graphql_is_mutation "$@" && api_write=1
  fi
  [ "$api_write" = "1" ] && action=post
fi

if [ -n "$action" ]; then
  allow_write "$action" "gh $*" || exit 1
  if [ "$SUB" = "pr create" ] && ! why=$(checklist_ok "$(git rev-parse HEAD 2>/dev/null)"); then
    echo "auto-new-day guard: gh pr create blocked by the push gate: $why" >&2
    exit 1
  fi
fi
PATH=$(echo "$PATH" | tr ':' '\n' | grep -v 'auto-new-day/guards' | paste -sd:) exec gh "$@"
SHIM
  chmod +x "$GUARDS_DIR/bin/gh"
fi
