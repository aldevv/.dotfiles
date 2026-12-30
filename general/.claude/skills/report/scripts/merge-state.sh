#!/usr/bin/env bash
# Print the closing block's live `Merge:` line for one PR (format.md, Facts lines).
# Every fact comes from GitHub or git this call; the model never builds the line by hand.
#
# Usage: merge-state.sh <pr-url|number> [--repo-dir <dir>] [--named]
#   --repo-dir  checkout of the PR branch, for the unpushed-commit count (default: cwd)
#   --named     label the line `Merge <repo>#<n>:` (runs that print several PRs)
set -euo pipefail

pr="" repo_dir=$PWD named=0
while [ $# -gt 0 ]; do
	case "$1" in
	--repo-dir)
		repo_dir=$2
		shift
		;;
	--named) named=1 ;;
	*) pr=$1 ;;
	esac
	shift
done
[ -n "$pr" ] || {
	echo "usage: merge-state.sh <pr-url|number> [--repo-dir <dir>] [--named]" >&2
	exit 2
}

BOTS='\[bot\]$|^github-actions$|^dependabot|^renovate|^coderabbitai|^copilot'

view=$(cd "$repo_dir" && gh pr view "$pr" --json url,number,state,isDraft,mergeable,mergeStateStatus,reviewDecision,baseRefName,headRefName,reviewRequests,statusCheckRollup)
url=$(jq -r .url <<<"$view")
num=$(jq -r .number <<<"$view")
# owner/repo from https://github.com/<owner>/<repo>/pull/<n>
slug=$(sed -E 's#https://[^/]+/([^/]+/[^/]+)/pull/.*#\1#' <<<"$url")
label="Merge:"
[ "$named" = 1 ] && label="Merge ${slug#*/}#$num:"

if [ "$(jq -r .state <<<"$view")" = MERGED ]; then
	echo "$label ✅ merged"
	exit 0
fi

# Latest decisive review per human reviewer; COMMENTED never overrides an approval.
decisive=$(gh api --paginate "repos/$slug/pulls/$num/reviews" |
	jq -rs --arg bots "$BOTS" 'add
		| map(select(.state == "APPROVED" or .state == "CHANGES_REQUESTED" or .state == "DISMISSED"))
		| map(select(.user.login | test($bots) | not))
		| group_by(.user.login) | map(last) | .[] | "\(.user.login)=\(.state)"')
approved=$(grep '=APPROVED$' <<<"$decisive" | cut -d= -f1 | paste -sd, - | sed 's/,/, /g' || true)
changes=$(grep '=CHANGES_REQUESTED$' <<<"$decisive" | cut -d= -f1 | paste -sd, - | sed 's/,/, /g' || true)
waiting=$(jq -r '[.reviewRequests[] | .login // .slug // .name] | join(", ")' <<<"$view")

# Does the base branch require resolved threads before merging? Open threads only gate the merge then.
# Unknown (no access to the rules): treated as not required, and the line says so.
base=$(jq -r .baseRefName <<<"$view")
threads_required=no
if rules=$(gh api "repos/$slug/rules/branches/$base" 2>/dev/null); then
	[ "$(jq -r '[.[] | select(.type == "pull_request") | .parameters.required_review_thread_resolution] | any' <<<"$rules")" = true ] && threads_required=yes
else
	threads_required=unknown
fi
if [ "$threads_required" != yes ] && prot=$(gh api "repos/$slug/branches/$base/protection" 2>/dev/null); then
	[ "$(jq -r '.required_conversation_resolution.enabled // false' <<<"$prot")" = true ] && threads_required=yes
fi

# Open threads, bucketed by the severity word in the root comment ("Medium:", "**Low:**", "blocker").
# A "(<x> confidence)" note is not a severity. No word found: unrated.
sev=$(gh api graphql -F o="${slug%/*}" -F r="${slug#*/}" -F n="$num" -f query='
	query($o:String!,$r:String!,$n:Int!){repository(owner:$o,name:$r){pullRequest(number:$n){
	reviewThreads(first:100){nodes{isResolved isOutdated comments(first:1){nodes{body}}}}}}}' |
	jq -r '[.data.repository.pullRequest.reviewThreads.nodes[]
		| select(.isResolved == false and .isOutdated == false)
		| (.comments.nodes[0].body // "" | .[0:160] | ascii_downcase | gsub("\\([a-z ]*confidence\\)"; "")) as $b
		| if ($b | test("blocker|critical|must.fix")) then "blocker"
		  elif ($b | test("\\bhigh\\b|\\bmajor\\b")) then "high"
		  elif ($b | test("\\bmedium\\b|\\bmoderate\\b")) then "medium"
		  elif ($b | test("\\blow\\b|\\bminor\\b|\\bnit\\b|suggestion")) then "low"
		  else "unrated" end]
		| "\(length) \(map(select(. == "blocker")) | length) \(map(select(. == "high")) | length) \(map(select(. == "medium")) | length) \(map(select(. == "low")) | length) \(map(select(. == "unrated")) | length)"')
read -r open_threads n_block n_high n_med n_low n_unrated <<<"$sev"

red=$(jq -r '[.statusCheckRollup[]
	| select((.conclusion // .state) as $c | ["FAILURE","ERROR","TIMED_OUT","ACTION_REQUIRED","CANCELLED"] | index($c))
	| .name // .context] | unique | join(", ")' <<<"$view")

branch=$(jq -r .headRefName <<<"$view")
unpushed=0
if git -C "$repo_dir" rev-parse --verify -q "origin/$branch" >/dev/null &&
	[ "$(git -C "$repo_dir" rev-parse --abbrev-ref HEAD)" = "$branch" ]; then
	unpushed=$(git -C "$repo_dir" rev-list --count "origin/$branch..HEAD")
fi

# Blocking reasons (open threads are followed by their severity counts) in the order the operator acts on them; Your move item 1 handles the first one.
reasons=()
if [ "$unpushed" -eq 1 ]; then reasons+=("1 unpushed commit"); elif [ "$unpushed" -gt 1 ]; then reasons+=("$unpushed unpushed commits"); fi
[ "$(jq -r .mergeable <<<"$view")" = CONFLICTING ] && reasons+=("merge conflict")
[ -n "$red" ] && reasons+=("CI red ($red)")
[ -n "$changes" ] && reasons+=("changes requested")
# Severity breakdown of the open threads, as plain text.
th=""
if [ "$open_threads" -gt 0 ]; then
	[ "$open_threads" -eq 1 ] && th="1 open thread" || th="$open_threads open threads"
	th="$th, $n_block blockers, $n_high high, $n_med medium, $n_low low"
	[ "$n_unrated" -gt 0 ] && th="$th, $n_unrated unrated"
fi
# Threads gate the merge only when the repo requires them resolved; otherwise they are information.
[ "$threads_required" = yes ] && [ -n "$th" ] && reasons+=("$th (resolution required)")
draft=""
[ "$(jq -r .isDraft <<<"$view")" = true ] && draft="**DRAFT**, remove it with \`gh pr ready $num -R $slug\`"
[ -z "$approved" ] && [ "$(jq -r .reviewDecision <<<"$view")" != APPROVED ] && reasons+=("no approval")
# GitHub says blocked for a reason none of the checks above names (a required team review, a ruleset).
ms=$(jq -r .mergeStateStatus <<<"$view")
if [ ${#reasons[@]} -eq 0 ] && [ -z "$draft" ]; then
	case "$ms" in
	BLOCKED) reasons+=("blocked by branch rules (GitHub mergeStateStatus BLOCKED)") ;;
	BEHIND) reasons+=("branch is behind its base") ;;
	DIRTY) reasons+=("merge conflict") ;;
	esac
fi

if [ -n "$approved" ]; then
	appr="approved: yes ($approved)"
elif [ "$(jq -r .reviewDecision <<<"$view")" = APPROVED ]; then
	appr="approved: yes (required reviewers)"
else
	appr="approved: no (waiting on ${waiting:-no reviewer requested})"
fi
[ -n "$changes" ] && appr="$appr, changes requested by $changes"

extra=""
if [ "$threads_required" != yes ] && [ -n "$th" ]; then
	extra=" · $th"
	[ "$threads_required" = unknown ] && extra="$extra (could not read the repo's thread rule)" || extra="$extra (resolving not required)"
fi
if [ ${#reasons[@]} -eq 0 ] && [ -n "$draft" ]; then
	echo "$label ⛔ $draft · $appr$extra"
elif [ ${#reasons[@]} -eq 0 ]; then
	echo "$label ✅ ready · $appr$extra"
else
	echo "$label ⛔ ${draft:+$draft · }blocked, $(
		IFS=,
		echo "${reasons[*]}" | sed 's/,/, /g'
	) · $appr$extra"
fi
