---
name: work-validate
description: Validate that the committed change in a repo in a gated tree (or a worktree of one) actually does what its ticket asks, by running a separate headless `claude -p` session whose prompt starts with /goal. Second of the two pre-push steps the work-pre-push hook requires (after work-code-review); on PASS it marks HEAD so `git push` / `glab mr create` / `gh pr create` go through. Triggers on "/work-validate", "validate this change", "run the validator", or a work-pre-push hook block naming work-validate. Not for reviewing code line by line (work-code-review), and not for testing a deploy on a host.
argument-hint: "[repo path]  # defaults to the current repo"
allowed-tools:
  - Bash
  - Read
  - Edit
  - Write
---

# work-validate

Checks the change against its goal (the ticket's acceptance criteria), with real evidence, in a fresh session that hasn't seen how the change was written. That fresh context is the point: it can't be anchored on the author's reasoning.

`<tree>` is the gated tree this repo belongs to: the nearest folder above the repo's main checkout that has `.claude/work-hooks/`.

## Steps

1. **Commit first.** The flag is tied to HEAD, and the runner refuses a dirty tree.
2. **Write the caller context** to a temp file: the ticket id and its acceptance criteria, or the goal in one line when there is no ticket (the validator fails with neither), the MR description, and anything the validator can't discover (for example "the test database isn't reachable from this machine"). Keep it to facts. Leave out your conclusions, so the validator checks the change, not your opinion of it.
3. **Size it.** Run `~/.claude/skills/create-work-hooks/scripts/change-profile.py <repo path>`.
   - `reusable.validate` is true: every commit already passed validation before. Run `~/.claude/skills/create-work-hooks/scripts/work-hooks-mark.sh validate <repo path> --reuse` and go to step 7.
   - `tier` is `light`: run the validator below with `WORK_VALIDATE_TIER=light` in front (core checks only, 10 minute cap).
   - `tier` is `full`: run it as is.
4. **Run it in the background**, since it can take up to 30 minutes:
   ```bash
   ~/.claude/skills/create-work-hooks/scripts/run-validator.sh <repo path> /tmp/validate-context.md
   ```
   The script runs `claude -p` in the repo with a short `/goal`, the checklist (`references/validator-prompt.md`) and any `<tree>/.claude/work-hooks/validator-rules.md` in the system prompt, `dontAsk` mode with a read-only tool allowlist (plus `<tree>/.claude/work-hooks/validator-tools.txt`), and `WORK_HOOKS_CHILD=1` so the child can never push. On `VALIDATION: PASS` it marks the validate step for HEAD; if the mark is refused, it prints FAIL instead.
5. **Read the evidence.** The runner prints the change's evidence folder (`evidence_dir` in the `change-profile.py` output; default `<tree>/.evidence/<repo>/<ticket, else branch>/<sha>/`). It holds `validation.md` (the validator's table and verdict), `commands.md` (every command it ran, with output), `transcript.jsonl`, `prompt.md`, `context.md`, `profile.json` and `stderr.log`. Report the table, verdict first, with the folder path.
6. **On FAIL, fix it without asking.** Fix the cause, commit, and run `work-code-review` and then this skill again (a new commit needs both), then retry the blocked command. Stop and ask the user only when the fix would change what the change is for (the ticket's goal, a product decision, the scope the user set), or after 3 FAIL cycles in a row.
7. **On PASS, close with `/report`, then retry.** Invoke the `report` skill (Skill tool) on `origin/<default branch>...HEAD` as a normal run, so it uses its own default format. Point it at the evidence folder so its notes and closing readout cover both steps (`review.md` and `validation.md`). Copy the written report it produces to `<evidence folder>/report.md`. If it can't open a pane (no tmux or no `hunk`), use its report-only mode. Then retry the blocked command (`git push`, `glab mr create`, `gh pr create`) right away.

## Rules

- Never write the validate flag or the evidence by hand, or on a FAIL. Only the runner marks on PASS, or `--reuse`, which checks the pass log itself.
- `WORK_VALIDATE_TIMEOUT` (seconds, default 1800) caps the run. A timeout counts as FAIL.
