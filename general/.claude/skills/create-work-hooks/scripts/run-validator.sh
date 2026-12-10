#!/usr/bin/env bash
# Run the validator as a headless `claude -p` session whose prompt starts with /goal,
# then mark the validate step for HEAD when it ends with `VALIDATION: PASS`.
# $1 = any path inside the repo, $2 = optional file with extra context (ticket text, MR description, the caller's notes)
# Tree-specific parts live in the repo's tree: the nearest folder above the repo's main checkout
# that has .claude/work-hooks/ (falls back to $WORK, else ~/work):
#   .claude/skills/work-validate/references/validator-prompt.md  the checklist (required)
#   .claude/work-hooks/validator-rules.md                         extra read-only rules (optional)
#   .claude/work-hooks/validator-tools.txt                        extra allowed tools, one per line (optional)
#   .claude/work-hooks/playbooks/<kind>.md                        how to prove a kind of change, overrides the generic one (optional)
set -uo pipefail

repo_path=${1:?usage: run-validator.sh <repo path> [extra context file]}
extra_file=${2:-}
# WORK_VALIDATE_TIER=light (from change-profile.py) needs only the core checks and gets a shorter cap.
tier=${WORK_VALIDATE_TIER:-full}
if [[ "$tier" == "light" ]]; then default_timeout=600; turns=20; steps="1-4 (main proofs only) and 6 (5 only when the change touches a team decision)"; else default_timeout=1800; turns=40; steps="1-6"; fi
timeout_s=${WORK_VALIDATE_TIMEOUT:-$default_timeout}
here=$(cd "$(dirname "$0")" && pwd)
mark="$here/work-hooks-mark.sh"
root=$(git -C "$repo_path" rev-parse --show-toplevel) || exit 2

# A worktree's tree is its main checkout's tree.
main=$(cd "$(git -C "$root" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)
tree=$main
while [[ "$tree" != "/" && ! -d "$tree/.claude/work-hooks" ]]; do tree=$(dirname "$tree"); done
[[ "$tree" == "/" ]] && tree=${WORK:-$HOME/work}
checklist="$tree/.claude/skills/work-validate/references/validator-prompt.md"
[[ -f "$checklist" ]] || { echo "VALIDATION: FAIL - no checklist at $checklist (run the create-work-hooks skill for $tree)"; exit 1; }
sha=$(git -C "$root" rev-parse HEAD)
branch=$(git -C "$root" rev-parse --abbrev-ref HEAD)

# Base = merge-base with the default branch (fall back to main/master/trunk/develop, then HEAD~1).
default=$(git -C "$root" symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null || true)
default=${default#origin/}
if [[ -z "$default" ]]; then
	for b in main master trunk develop; do git -C "$root" rev-parse -q --verify "origin/$b" >/dev/null && default=$b && break; done
fi
base=$(git -C "$root" merge-base HEAD "origin/${default:-HEAD~1}" 2>/dev/null || git -C "$root" rev-parse HEAD~1)

# One playbook per kind of change (sql, api, deploy...): the tree's own version wins over the generic one.
kinds=$(python3 "$here/change-profile.py" "$root" 2>/dev/null | python3 -c 'import json,sys; print(" ".join(json.load(sys.stdin)["kinds"]))' 2>/dev/null)
playbooks=()
for kind in $kinds; do
	for pb in "$tree/.claude/work-hooks/playbooks/$kind.md" "$here/../references/playbooks/$kind.md"; do
		[[ -f "$pb" ]] && { playbooks+=("$pb"); break; }
	done
done

if [[ -n "$(git -C "$root" status --porcelain --untracked-files=no)" ]]; then
	echo "VALIDATION: FAIL - $root has uncommitted changes, commit first so the result matches HEAD"
	exit 1
fi

# Everything the run saw and did goes in the change's evidence folder (layout in evidence.py).
evidence_dir=$(python3 "$here/evidence.py" dir "$root") || { echo "VALIDATION: FAIL - could not create the evidence folder"; exit 1; }
prompt_file="$evidence_dir/prompt.md"
log="$evidence_dir/validation.md"
python3 "$here/change-profile.py" "$root" >"$evidence_dir/profile.json" 2>/dev/null
[[ -n "$extra_file" && -f "$extra_file" ]] && cp "$extra_file" "$evidence_dir/context.md"


# /goal conditions are capped at 4000 characters, so the goal stays short and the
# instructions (rules, commits, caller context, checklist) go in the system prompt.
goal="/goal Validate the change on branch \`$branch\` in \`$root\` (commits ${base:0:10}..${sha:0:10}) by following the validator instructions in your system prompt. The goal is met when the transcript shows the ticket or caller-stated goal you checked against, the test command output or the pipeline URL and status you relied on, a table row for each of instruction steps $steps (done, or skipped with a reason)${kinds:+, a row with the main proof of each playbook (${kinds// /, }) run or skipped with a reason}, and a last line of exactly \`VALIDATION: PASS\` or \`VALIDATION: FAIL - <one-line reason>\`. If that isn't reached within $turns turns, end with \`VALIDATION: FAIL - ran out of turns\`."
{
	cat <<EOF
You are a read-only validator for branch \`$branch\` in \`$root\` (commits ${base:0:10}..${sha:0:10}, default branch \`${default:-unknown}\`). Never: git write ops (commit, push, checkout -b, reset, stash), opening or changing MRs/PRs, chat/ticket/wiki writes, playing or retrying pipeline jobs, deploys, or writes to any live database. Edit no files in the repo; scratch files go under /tmp.

Commits:
$(git -C "$root" log --format='- %h %s' "$base..$sha")

Changed files:
$(git -C "$root" diff --stat "$base..$sha" | tail -40)
EOF
	if [[ -n "$extra_file" && -f "$extra_file" ]]; then
		printf '\nContext from the caller:\n'
		cat "$extra_file"
	fi
	[[ -f "$tree/.claude/work-hooks/validator-rules.md" ]] && { printf '\n'; cat "$tree/.claude/work-hooks/validator-rules.md"; }
	cat "$checklist"
	if [[ ${#playbooks[@]} -gt 0 ]]; then
		printf '\nPlaybooks for the kinds of change in this diff (%s). Run each main proof, light tier included; run the full checks on the full tier:\n' "$kinds"
		for pb in "${playbooks[@]}"; do printf '\n'; cat "$pb"; done
	fi
} | sed "s#<tree>#$tree#g" >"$prompt_file"

# dontAsk denies anything not listed, so text the validator reads (tickets, chat) can't steer it into writes.
# Interpreters and curl can still write if misused: the prompt rules and the hook's child guard
# (no push, no MR/PR changes, no GitLab/GitHub API writes) cover that. A sandbox would close it fully.
allowed=(Read Grep Glob WebFetch WebSearch Agent Skill
	"Bash(git log *)" "Bash(git diff *)" "Bash(git show *)" "Bash(git status *)" "Bash(git rev-parse *)" "Bash(git merge-base *)" "Bash(git branch *)" "Bash(git fetch *)"
	"Bash(glab api *)" "Bash(glab mr view *)" "Bash(glab mr list *)" "Bash(glab ci *)" "Bash(curl *)"
	"Bash(python3 *)" "Bash(python *)" "Bash(pytest *)" "Bash(tox *)" "Bash(make *)" "Bash(go test *)" "Bash(go vet *)" "Bash(npm test *)" "Bash(npm run *)" "Bash(sqlfluff *)" "Bash(uv *)"
	"Bash(cat *)" "Bash(head *)" "Bash(tail *)" "Bash(grep *)" "Bash(rg *)" "Bash(ls *)" "Bash(find *)" "Bash(jq *)" "Bash(wc *)" "Bash(sed -n *)" "Bash(awk *)")
if [[ -f "$tree/.claude/work-hooks/validator-tools.txt" ]]; then
	while IFS= read -r tool; do [[ -n "$tool" && "$tool" != \#* ]] && allowed+=("$tool"); done <"$tree/.claude/work-hooks/validator-tools.txt"
fi

echo "validator ($tier${kinds:+, kinds: $kinds}): $root @ ${sha:0:10}, evidence $evidence_dir"
(cd "$root" && WORK_HOOKS_CHILD=1 perl -e 'alarm shift; exec @ARGV' "$timeout_s" \
	claude -p "$goal" --append-system-prompt "$(cat "$prompt_file")" --permission-mode dontAsk --allowedTools "${allowed[@]}" --add-dir "$tree" \
	--output-format stream-json --verbose </dev/null) >"$evidence_dir/transcript.jsonl" 2>"$evidence_dir/stderr.log"
rc=$?
python3 "$here/evidence.py" transcript "$evidence_dir/transcript.jsonl" "$evidence_dir"

verdict=$(grep -E '^VALIDATION: (PASS|FAIL)' "$log" | tail -n1)
[[ -z "$verdict" ]] && verdict="VALIDATION: FAIL - no verdict line (claude exit $rc, see $evidence_dir)"

if [[ "$verdict" == "VALIDATION: PASS" ]]; then
	if [[ "$(git -C "$root" rev-parse HEAD)" != "$sha" ]]; then
		verdict="VALIDATION: FAIL - HEAD moved during validation, rerun on the new commit"
	elif ! mark_out=$("$mark" validate "$root" --summary "$(git -C "$root" log -1 --format=%s)" 2>&1); then
		verdict="VALIDATION: FAIL - validate flag not written: $mark_out"
	fi
fi
echo "$verdict"
[[ "$verdict" == "VALIDATION: PASS" ]] || exit 1
echo "$mark_out"
