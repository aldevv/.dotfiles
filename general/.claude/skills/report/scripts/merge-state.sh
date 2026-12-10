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

view=$(cd "$repo_dir" && gh pr view "$pr" --json url,number,state,isDraft,mergeable,headRefName,reviewRequests,statusCheckRollup)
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

open_threads=$(gh api graphql -F o="${slug%/*}" -F r="${slug#*/}" -F n="$num" -f query='
	query($o:String!,$r:String!,$n:Int!){repository(owner:$o,name:$r){pullRequest(number:$n){
	reviewThreads(first:100){nodes{isResolved isOutdated}}}}}' |
	jq '[.data.repository.pullRequest.reviewThreads.nodes[] | select(.isResolved == false and .isOutdated == false)] | length')

red=$(jq -r '[.statusCheckRollup[]
	| select((.conclusion // .state) as $c | ["FAILURE","ERROR","TIMED_OUT","ACTION_REQUIRED","CANCELLED"] | index($c))
	| .name // .context] | unique | join(", ")' <<<"$view")

branch=$(jq -r .headRefName <<<"$view")
unpushed=0
if git -C "$repo_dir" rev-parse --verify -q "origin/$branch" >/dev/null &&
	[ "$(git -C "$repo_dir" rev-parse --abbrev-ref HEAD)" = "$branch" ]; then
	unpushed=$(git -C "$repo_dir" rev-list --count "origin/$branch..HEAD")
fi

# Blocking reasons in the order the operator acts on them; Your move item 1 handles the first one.
reasons=()
[ "$unpushed" -gt 0 ] && reasons+=("$unpushed unpushed commits")
[ "$(jq -r .mergeable <<<"$view")" = CONFLICTING ] && reasons+=("merge conflict")
[ -n "$red" ] && reasons+=("CI red ($red)")
[ -n "$changes" ] && reasons+=("changes requested")
[ "$open_threads" -gt 0 ] && reasons+=("$open_threads open threads")
[ "$(jq -r .isDraft <<<"$view")" = true ] && reasons+=("draft")
[ -z "$approved" ] && reasons+=("no approval")

if [ -n "$approved" ]; then
	appr="approved: yes ($approved)"
else
	appr="approved: no (waiting on ${waiting:-no reviewer requested})"
fi
[ -n "$changes" ] && appr="$appr, changes requested by $changes"

if [ ${#reasons[@]} -eq 0 ]; then
	echo "$label ✅ ready · $appr"
else
	echo "$label ⛔ blocked, $(
		IFS=,
		echo "${reasons[*]}" | sed 's/,/, /g'
	) · $appr"
fi
