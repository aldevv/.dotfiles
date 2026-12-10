---
name: work-code-review
description: Review the committed diff of a repo in a gated tree (or a worktree of one) against its default branch before it's pushed - correctness, security, regressions, the repo's own CLAUDE.md rules and the tree's lazy rules - with every non-trivial finding verified by subagents. First of the two pre-push steps the work-pre-push hook requires (then work-validate); it fixes what it finds without asking, then marks HEAD as reviewed and hands off to work-validate. Triggers on "/work-code-review", "review before I push", "run the code review step", or a work-pre-push hook block naming work-code-review. Not for posting comments on someone else's MR/PR, and not for checking the change meets its ticket (work-validate).
argument-hint: "[repo path]  # defaults to the current repo"
allowed-tools:
  - Bash
  - Read
  - Edit
  - Write
  - Agent
  - Skill
---

# work-code-review

`<tree>` is the gated tree this repo belongs to: the nearest folder above the repo's main checkout that has `.claude/work-hooks/`.

## Steps

1. **Scope the diff.** In the repo, commit first (the flag is tied to HEAD). Base = `git merge-base HEAD origin/<default branch>`, where the default branch is `git symbolic-ref --short refs/remotes/origin/HEAD` (works in worktrees too). Stack, repo memory and CI jobs are in the repo's row of `<tree>/.claude/work-hooks/repos.md`; a worktree uses its main checkout's row. List `git log` and `git diff --stat` for `base..HEAD`.
   Then size it: run `~/.claude/skills/create-work-hooks/scripts/change-profile.py <repo path>` and follow the result.
   - `reusable.review` is true: every commit already passed review before (same patch, for example a stacked branch that was fast-forwarded, or a cherry-pick). Run `~/.claude/skills/create-work-hooks/scripts/work-hooks-mark.sh review <repo path> --reuse` and go straight to `work-validate`. Done.
   - `tier` is `light` (small, no risky files): do steps 2, 3 and 6 to 8 only. Review the diff yourself instead of running the `code-review` skill, and send a finding to a subagent only when it's a claim about behavior.
   - `tier` is `full`: every step.
   - `similar_past_changes` lists earlier reviews of this repo. If one is the same kind of change, reuse what it checked and spend the time on what's different.
2. **Load the rules that apply.** `<tree>/CLAUDE.md`, the repo's `CLAUDE.md` / `CLAUDE.local.md`, and each `<tree>/.claude/lazy/*.md` whose "Read when" matches the changed files or topic. Also `~/.claude/lazy/code/code.md`.
3. **Review.** Run the built-in `code-review` skill (not the `code-review:code-review` plugin, which reviews GitHub PRs) as `high <current branch>`. Check its output covers the files from step 1's diffstat; if it reviewed nothing (an empty working diff), review `git diff base..HEAD` yourself. Add your own pass for what it can't know: violations of the rules loaded in step 2 (cite file:line of the rule), changes outside the ticket's scope, and secrets or credentials in the diff.
4. **Pull outside evidence when a finding depends on it**, read-only, from the sources the tree's lazy index documents:
   - How another team's code behaves: read its repo first.
   - Team decisions on this ticket or app: chat search.
   - Runtime behavior in an environment: the tree's log and trace systems.
5. **Verify every non-trivial finding with subagents** (`~/.claude/rules/review.md`): one verifier per finding, in parallel. Give each verifier the code and the claim, not your reasoning, and the evidence level it must reach (reproduce for behavior, cite for API claims). Drop or downgrade what doesn't survive.
6. **Report** a table: finding, severity (Blocker / Major / Minor), evidence, `checked:` pointer, status. Verdict first. Save the same table to `review.md` in the change's evidence folder (`evidence_dir` in the `change-profile.py` output from step 1); the mark refuses without it.
7. **Fix, don't ask.** Fix every surviving finding right away, Minor ones included, then commit and start again from step 1. Don't ask the user first. Stop and ask only when the fix would change what the change is for: the ticket's goal, a product decision, or the scope the user set. Skip a finding instead of fixing it only when the fix is clearly worse (say why in the report). After 3 review cycles with findings still left, stop and report: the same problem coming back means the approach needs a decision.
8. **Gate.** When a cycle ends with no findings left to fix, run `~/.claude/skills/create-work-hooks/scripts/work-hooks-mark.sh review <repo path> --summary "<one line: what kind of change this is>"`, then go straight on to `work-validate` and, once it passes, retry the blocked command. No pause for the user anywhere in between.

## Rules

- Read-only on everything outside the repo: no MR/PR comments, no chat or ticket writes.
- Never mark a review you didn't finish, and never mark to get past the hook.
