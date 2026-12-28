#!/usr/bin/env bash
# head-reviews.sh: review a shared library that has no PR, and your open PRs that
# use it, once per commit. Repos come from the profile's discovery.review_repos:
#   [{repo: "owner/lib", dependents: [{repo: "owner/app", file: "go.mod", contains: "owner/lib"}]}]
# A dependent PR counts when <file> at its head contains <contains>.
#
# Usage:
#   head-reviews.sh plan     --profile <p> [--force]
#     Prints a JSON array, one row per commit: {kind, repo, sha, base, url, title, window,
#     dependents, status, reason}. status: dispatch | reviewed | in-flight | stuck | error.
#   head-reviews.sh dispatch --profile <p> --date-dir <d> [--force] [--dry-run]
#     Runs plan, then opens one AUTO-head-reviews window per "dispatch" row, appends it to
#     <d>-create.md and claims the commit. Prints the rows plus `spawn`.
#   head-reviews.sh done     --repo <owner/name> --sha <full sha> --verdict yes|no
#                            --reason <line> --report <file> --checks <file>
#     Records the commit as reviewed. Refuses an empty report, a checks file for another
#     commit, and verdict yes when a check failed.
#
# Ledger: <state_dir>/head-reviews/<owner>/<name>/<sha>.json. Only `done` ends the retries: a
# claim from an earlier day is dispatched again, up to 3 times, then reported as stuck.
# Exit: 0 ok, 2 bad input, 3 a lookup or spawn failed (the other rows are still handled).
set -euo pipefail

SCRIPTS_DIR="$(CDPATH= cd "$(dirname "$0")" && pwd)"
STATE_DIR="${AUTO_NEW_DAY_STATE_DIR:-$HOME/.local/state/auto-new-day}"
TMUX_DISPATCH="${HEAD_REVIEWS_TMUX_DISPATCH:-$SCRIPTS_DIR/tmux-dispatch.sh}"
SESSION=AUTO-head-reviews
MAX_ATTEMPTS=3
TODAY=$(date +%F)

usage() { sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; }
die() { echo "head-reviews.sh: $*" >&2; exit 2; }

CMD="${1:-}"
case "$CMD" in
  plan|dispatch|done) shift ;;
  -h|--help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac

PROFILE="" DATE_DIR="" REPO="" SHA="" VERDICT="" REASON="" REPORT="" CHECKS=""
FORCE=0 DRY_RUN=0
while [ $# -gt 0 ]; do
  case "$1" in
    --profile)  PROFILE="${2:-}"; shift 2 ;;
    --date-dir) DATE_DIR="${2:-}"; shift 2 ;;
    --repo)     REPO="${2:-}"; shift 2 ;;
    --sha)      SHA="${2:-}"; shift 2 ;;
    --verdict)  VERDICT="${2:-}"; shift 2 ;;
    --reason)   REASON="${2:-}"; shift 2 ;;
    --report)   REPORT="${2:-}"; shift 2 ;;
    --checks)   CHECKS="${2:-}"; shift 2 ;;
    --force)    FORCE=1; shift ;;
    --dry-run)  DRY_RUN=1; shift ;;
    *) die "unknown arg: $1" ;;
  esac
done

is_sha() { [[ "$1" =~ ^[0-9a-f]{40}$ ]]; }
ledger_file() { echo "$STATE_DIR/head-reviews/$1/$2.json"; }

write_ledger() {
  local file="$1"
  mkdir -p "$(dirname "$file")"
  cat >"$file.partial"
  mv "$file.partial" "$file"
}

last_reviewed_sha() {
  local repo="$1" url="$2" dir="$STATE_DIR/head-reviews/$1"
  [ -d "$dir" ] || return 0
  find "$dir" -name '*.json' -exec cat {} + |
    jq -rs --arg url "$url" '[.[] | select(.status == "done" and .url == $url)] | sort_by(.doneAt) | last | .sha // empty'
}

commit_status() {
  local file status claimed_day attempts
  file=$(ledger_file "$1" "$2")
  if [ "$FORCE" = 1 ]; then echo "dispatch|forced"; return; fi
  if [ ! -f "$file" ]; then echo "dispatch|new commit"; return; fi
  status=$(jq -r .status "$file")
  attempts=$(jq -r '.attempts // 1' "$file")
  claimed_day=$(jq -r '.claimedAt // "" | .[0:10]' "$file")
  if [ "$status" = done ]; then
    echo "reviewed|$(jq -r '"\(.doneAt[0:10]), verdict \(.verdict), \(.report)"' "$file")"
  elif [ "$claimed_day" = "$TODAY" ]; then
    echo "in-flight|claimed today"
  elif [ "$attempts" -ge "$MAX_ATTEMPTS" ]; then
    echo "stuck|$attempts attempts, no report; rerun with --force"
  else
    echo "dispatch|retry, attempt $attempts left no report"
  fi
}

row() {
  local kind="$1" repo="$2" sha="$3" url="$4" title="$5" window="$6" dependents="$7" status reason
  IFS='|' read -r status reason <<<"$(commit_status "$repo" "$sha")"
  jq -cn --arg kind "$kind" --arg repo "$repo" --arg sha "$sha" --arg url "$url" --arg title "$title" \
    --arg window "$window" --arg base "$(last_reviewed_sha "$repo" "$url")" --argjson dependents "$dependents" \
    --arg status "$status" --arg reason "$reason" \
    '{kind: $kind, repo: $repo, sha: $sha, base: ($base | select(. != "") // null), url: $url, title: $title,
      window: $window, dependents: $dependents, status: $status, reason: $reason}'
}

error_row() {
  jq -cn --arg repo "$1" --arg reason "$2" '{kind: "error", repo: $repo, status: "error", reason: $reason}'
}

file_contains() {
  local repo="$1" sha="$2" file="$3" text="$4" body
  body=$(gh api -H 'Accept: application/vnd.github.raw+json' "repos/$repo/contents/$file?ref=$sha") || return 2
  grep -qF -- "$text" <<<"$body"
}

plan_library() {
  local entry="$1" lib lib_sha dep repo file text prs pr sha rc head
  local dependents='[]' pr_rows=()
  lib=$(jq -r .repo <<<"$entry")
  if ! lib_sha=$(gh api "repos/$lib/commits/HEAD" --jq .sha) || ! is_sha "$lib_sha"; then
    error_row "$lib" "could not read the default branch head"
    return
  fi
  while IFS= read -r dep; do
    [ -n "$dep" ] || continue
    repo=$(jq -r .repo <<<"$dep")
    file=$(jq -r .file <<<"$dep")
    text=$(jq -r .contains <<<"$dep")
    if ! prs=$(gh pr list -R "$repo" --author @me --state open --limit 100 --json number,url,title,headRefOid --jq .); then
      error_row "$repo" "could not list open PRs"
      continue
    fi
    local has_pr=0
    while IFS= read -r pr; do
      [ -n "$pr" ] || continue
      sha=$(jq -r .headRefOid <<<"$pr")
      rc=0
      file_contains "$repo" "$sha" "$file" "$text" || rc=$?
      if [ "$rc" = 2 ]; then
        error_row "$repo" "could not read $file at ${sha:0:8}"
        continue
      fi
      [ "$rc" = 0 ] || continue
      has_pr=1
      dependents=$(jq -c --arg r "$repo" --arg s "$sha" '. + [{repo: $r, sha: $s}]' <<<"$dependents")
      pr_rows+=("$(row pr "$repo" "$sha" "$(jq -r .url <<<"$pr")" "$(jq -r .title <<<"$pr")" \
        "${repo#*/}#$(jq -r .number <<<"$pr")-${sha:0:8}" "$(jq -cn --arg r "$lib" --arg s "$lib_sha" '[{repo: $r, sha: $s}]')")")
    done < <(jq -c '.[]' <<<"$prs")
    if [ "$has_pr" = 0 ]; then
      if ! head=$(gh api "repos/$repo/commits/HEAD" --jq .sha) || ! is_sha "$head"; then
        error_row "$repo" "could not read the default branch head"
        continue
      fi
      rc=0
      file_contains "$repo" "$head" "$file" "$text" || rc=$?
      if [ "$rc" = 0 ]; then
        dependents=$(jq -c --arg r "$repo" --arg s "$head" '. + [{repo: $r, sha: $s}]' <<<"$dependents")
      elif [ "$rc" = 2 ]; then
        error_row "$repo" "could not read $file on the default branch"
      fi
    fi
  done < <(jq -c '.dependents[]?' <<<"$entry")
  row repo "$lib" "$lib_sha" "https://github.com/$lib" "${lib#*/} default branch" "${lib#*/}-${lib_sha:0:8}" "$dependents"
  [ "${#pr_rows[@]}" = 0 ] || printf '%s\n' "${pr_rows[@]}"
}

build_plan() {
  [ -n "$PROFILE" ] || die "--profile is required"
  jq -e '(.discovery.review_repos // []) | type == "array" and all(.[]; (.repo | type) == "string"
         and all(.dependents[]?; (.repo and .file and .contains)))' "$PROFILE" >/dev/null 2>&1 \
    || die "bad profile or discovery.review_repos: $PROFILE"
  while IFS= read -r entry; do
    [ -n "$entry" ] && plan_library "$entry"
  done < <(jq -c '.discovery.review_repos[]?' "$PROFILE") | jq -s 'unique_by([.kind, .repo, .sha, .reason])'
}

claim() {
  local row="$1" file attempts=0
  file=$(ledger_file "$(jq -r .repo <<<"$row")" "$(jq -r .sha <<<"$row")")
  [ -f "$file" ] && attempts=$(jq -r '.attempts // 0' "$file")
  jq --arg at "$(date -Iseconds)" --argjson n "$((attempts + 1))" \
    '{repo, sha, url, kind, window, status: "claimed", claimedAt: $at, attempts: $n}' <<<"$row" | write_ledger "$file"
}

spawn() {
  local row="$1" window item work_root boot invocation args payload create log
  window=$(jq -r .window <<<"$row")
  item="review-${window//#/-}"
  work_root=$(jq -r '.working_root // "."' "$PROFILE")
  work_root="${work_root/#\~/$HOME}"
  payload="$DATE_DIR/dispatch/$item.json"
  create="$(dirname "$DATE_DIR")/$(basename "$DATE_DIR")-create.md"
  log="$DATE_DIR/logs/${window//#/-}.log"
  mkdir -p "$DATE_DIR/dispatch" "$DATE_DIR/logs"
  jq --arg key "$(jq -r '"\(.repo)@\(.sha)"' <<<"$row")" '. + {key: $key, bucket: "head-reviews"}' <<<"$row" >"$payload"

  boot="AUTO_NEW_DAY_SCRIPTS_DIR=$SCRIPTS_DIR AUTO_NEW_DAY_STATE_DIR=$STATE_DIR AUTO_NEW_DAY_PROFILE=$PROFILE \"$SCRIPTS_DIR/bootstrap-window.sh\" --profile review --bucket head-reviews --date-dir \"$DATE_DIR\" --window ${window//#/-} --final-cwd \"$work_root\""
  args="--no-subagents --payload $payload"
  invocation="NO_SUBAGENTS=1 claude --dangerously-skip-permissions \"/auto-new-day:head-reviews $args\""

  touch "$create"
  grep -qxF "## AUTO-5-head-reviews" "$create" || printf '\n## AUTO-5-head-reviews\n' >>"$create"
  grep -qxF "### Window: $window" "$create" ||
    printf '\n### Window: %s\n#### bootstrap\n```\n%s\n```\n#### claude invocation\n```\n%s\n```\n' "$window" "$boot" "$invocation" >>"$create"
  "$TMUX_DISPATCH" "$SESSION" "$window" "$work_root" "$boot" "$invocation" --log "$log" | tail -1
}

cmd_dispatch() {
  [ -n "$DATE_DIR" ] && [ -d "$DATE_DIR" ] || die "--date-dir must exist"
  local plan row result failed=0 out='[]'
  plan=$(build_plan)
  while IFS= read -r row; do
    result="-"
    if [ "$(jq -r .status <<<"$row")" = dispatch ]; then
      if [ "$DRY_RUN" = 1 ]; then
        result="dry-run"
      else
        result=$(spawn "$row") || true
        case "$result" in
          spawned*|queued*) claim "$row" ;;
          skipped*) ;;
          *) failed=1 ;;
        esac
      fi
    fi
    out=$(jq -c --argjson row "$row" --arg spawn "$result" '. + [$row + {spawn: $spawn}]' <<<"$out")
  done < <(jq -c '.[]' <<<"$plan")
  jq . <<<"$out"
  if [ "$failed" = 1 ] || jq -e 'any(.[]; .status == "error")' <<<"$plan" >/dev/null; then exit 3; fi
}

cmd_done() {
  local file prior window
  [[ "$REPO" == */* ]] || die "--repo must be owner/name"
  is_sha "$SHA" || die "--sha must be the full 40 character commit"
  [[ "$VERDICT" =~ ^(yes|no)$ ]] || die "--verdict must be yes or no"
  [ -n "$REASON" ] || die "--reason is required"
  [ -s "$REPORT" ] || die "report is missing or empty: $REPORT"
  jq -e --arg sha "$SHA" '.sha == $sha and (.checks | length) > 0' "$CHECKS" >/dev/null 2>&1 \
    || die "checks file is missing, empty or for another commit: $CHECKS"
  if [ "$VERDICT" = yes ] && jq -e 'any(.checks[]; .status == "fail")' "$CHECKS" >/dev/null; then
    die "verdict yes refused, failed checks: $(jq -r '[.checks[] | select(.status == "fail") | .name] | join(", ")' "$CHECKS")"
  fi
  file=$(ledger_file "$REPO" "$SHA")
  [ -f "$file" ] || die "no claim for $REPO@$SHA, dispatch it first"
  prior=$(cat "$file")
  jq --arg at "$(date -Iseconds)" --arg v "$VERDICT" --arg r "$REASON" --arg report "$REPORT" --slurpfile c "$CHECKS" \
    '. + {status: "done", doneAt: $at, verdict: $v, reason: $r, report: $report, checks: $c[0].checks}' <<<"$prior" | write_ledger "$file"
  window=$(jq -r .window <<<"$prior")
  "$SCRIPTS_DIR/dispatch-done.sh" write --window "${window//#/-}" --verdict "$VERDICT" --reason "$REASON" \
    --diff-range "$SHA" --artifact "report=$REPORT" --artifact "checks=$CHECKS"
  echo "$file"
}

case "$CMD" in
  plan)
    plan=$(build_plan)
    jq . <<<"$plan"
    jq -e 'any(.[]; .status == "error")' <<<"$plan" >/dev/null && exit 3
    exit 0 ;;
  dispatch) cmd_dispatch ;;
  done)     cmd_done ;;
esac
