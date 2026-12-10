---
name: create-work-hooks
description: Create, refresh or repair a pre-push gate for every git repo in a gated tree (default $WORK, else ~/work, plus ~/worktrees/work; pass any other folder as the argument). A PreToolUse hook blocks `git push`, `glab mr create` and `gh pr create` until two step skills, work-code-review then work-validate, have passed for every pushed commit. This skill wires the hook, builds the repo catalog the steps read, and creates or tailors those step skills from the tree's CLAUDE.md, lazy rules and repos, so they check tests, CI, chat decisions, logs and codebase patterns. Triggers on "/create-work-hooks", "set up the work hooks", "refresh the work hooks", "the pre-push review isn't running", "add <repo> to the work hooks", or after cloning a repo or adding a lazy rule file in the tree. Not for personal or dotfiles hooks (~/.claude/lazy/hooks.md), and not for running a review (work-code-review) or validation (work-validate) itself.
argument-hint: "[tree path]  # folder to gate, default $WORK (else ~/work)"
allowed-tools:
  - Bash
  - Read
  - Edit
  - Write
  - Agent
---

# create-work-hooks

Generic machinery lives here; everything specific to the tree (repo names, tools, log systems, ticket tracker) lives inside the tree and never comes back into this skill.

Flow per push: the hook blocks, `work-code-review` fixes what it finds and saves `review.md`, `work-validate` runs the validator and saves its evidence, and on PASS it closes with a `/report` run (the `report` skill's own default format, also saved as `report.md` in the evidence folder) before the blocked command is retried.

## Pieces

| Piece | Path | Job |
|---|---|---|
| Hook | `scripts/work-pre-push.sh` + `scripts/work-pre-push.py` | PreToolUse on Bash. The `.sh` is a cheap text check, the `.py` parses the command (quotes, `$HOME`/`$WORK`/`~`, `cd`/`pushd`, `git -C`/`-c`/`--git-dir`, `bash -c`, `eval`, backticks, `for`/`if`, `timeout`/`xargs`, heredocs). For a repo under a gated root it denies push / MR / PR creation until both flags exist for every pushed commit. It also denies `--all`/`--mirror`/`--tags`, a push after a commit or checkout in the same command, and any push or GitLab/GitHub write from a validator run (`WORK_HOOKS_CHILD=1`). Errors fail closed. Roots: `WORK_HOOKS_ROOTS` (colon-separated) if set, else `~/.config/work-hooks/roots` (one path per line, written by `install.sh`), else `$WORK` (or `~/work`) plus `~/worktrees/work`. |
| Flag writer | `scripts/work-hooks-mark.sh` | `review` or `validate` flag for HEAD under `~/.cache/work-hooks/<repo hash>/<sha>.<step>`, plus a line in the pass log. Refuses a dirty tree. `--reuse` marks only when every commit already passed that step. |
| Sizing | `scripts/change-profile.py` | Size, risky files, tier (`light` or `full`), kinds of change (`sql`, `api`, `deploy`, `ci`, `deps`, `code`), whether an earlier pass covers every commit (by git patch-id, so a fast-forward or cherry-pick still counts), and past changes to the same repo. Pass log: `~/.cache/work-hooks/history.jsonl`. |
| Validator runner | `scripts/run-validator.sh` | Headless `claude -p` with a short `/goal`, the checklist in the system prompt, `dontAsk` mode and a read-only tool allowlist. Marks validate on PASS. |
| Catalog | `scripts/scan-repos.py <tree>` -> `<tree>/.claude/work-hooks/repos.md` | Default branch, stack, repo memory, pre-commit and default-branch CI jobs per repo. |
| Evidence | `scripts/evidence.py` | Proof that each step passed for this HEAD, in one folder per change: default `<tree>/.evidence/<repo>/<ticket, else branch>/<sha>/` with `review.md`, `validation.md`, `commands.md` (every validator command and its output), `transcript.jsonl`, `prompt.md`, `context.md`, `profile.json`, `stderr.log`, `report.md` and `summary.md`. A `latest` link sits next to the sha folders and `INDEX.md` at the root has one line per pass. The mark refuses a step with no evidence, so a flag always has its proof next to it. |
| Playbooks | `references/playbooks/<kind>.md` | How to prove each kind of change: a main proof that always runs (light tier too) and the full checks. The validator gets one per kind in the diff, the tree's own version first. |
| Step templates | `references/step-templates/` | Generic `work-code-review` and `work-validate` skills plus the validator checklist. |
| Tests | `scripts/test-hook.sh` | 62 synthetic hook cases, 3 mark checks, 8 sizing and reuse checks, 7 kind and playbook checks and 8 evidence checks, against throwaway repos under a temp HOME. Prints `failures: 0` when the hook is right. |
| Explainer | `references/work-hooks-flow.pdf` | How the whole flow works. |

Tree-specific files. `<tree>` is the folder given as the argument (default `$WORK`, else `~/work`); for a repo, it's the nearest folder above its main checkout that has `.claude/work-hooks/`. All optional except the step skills:

| Path in the tree | What goes there |
|---|---|
| `<tree>/.claude/skills/work-code-review/`, `work-validate/` | The step skills, tailored to the tree |
| `<tree>/.claude/skills/work-validate/references/validator-prompt.md` | The validator checklist |
| `<tree>/.claude/work-hooks/validator-rules.md` | Extra read-only rules for the validator (database clone conventions, systems it must never write to) |
| `<tree>/.claude/work-hooks/risk.txt` | Extra risky-file globs, one per line, that always get the full check |
| `<tree>/.claude/work-hooks/kinds.txt` | Extra `<kind> <glob>` lines, for example a repo whose whole tree is an API |
| `<tree>/.claude/work-hooks/playbooks/<kind>.md` | The tree's version of a playbook: its real environments, clone rules, test hosts and evidence sources |
| `<tree>/.claude/work-hooks/evidence-layout` | One line, the evidence folder layout with `{repo}` `{ref}` `{ticket}` `{branch}` `{sha}`, relative to the tree or absolute/`~` (default `.evidence/{repo}/{ref}/{sha}`; `{ref}` is the ticket id when there is one, else the branch) |
| `<tree>/.claude/work-hooks/validator-tools.txt` | Extra allowed tools, one per line (a chat CLI, a DB query CLI, an MCP server name) |

## Steps

1. **Pick the tree and load context.** The tree is the argument, else `$WORK`, else `~/work`. Read `~/.claude/lazy/hooks.md` and `~/.claude/lazy/skills.md`, then `<tree>/CLAUDE.md` and its lazy index.
2. **Install or refresh.** Run `scripts/install.sh <tree>`. It backs up `~/.claude/settings.json` and wires the hook once (local settings only, since it only matters on machines with the tree), adds the tree to the roots file, and rebuilds the tree's catalog.
3. **Create or tailor the step skills.** If `<tree>/.claude/skills/work-code-review/` or `work-validate/` is missing, copy it from `references/step-templates/` and replace `<tree>` with the real path. Then diff the tree's lazy index against the files those skills name: each lazy file that covers a kind of change (migrations, values files, MR text) gets one line in work-code-review step 2, and each evidence source (log system, ticket tracker, chat search, database mirror) gets one line in work-code-review step 4 and the matching step of `validator-prompt.md`. Add the CLIs those sources need to `validator-tools.txt`. Then write `<tree>/.claude/work-hooks/playbooks/<kind>.md` for each kind the tree's lazy files say something about: start from the generic playbook and swap in the tree's real database copy rule, test environment, spec location and render job, pointing at the lazy file instead of copying it. Add `kinds.txt` lines for repos the default globs miss. Repo-specific test commands belong in that repo's `CLAUDE.md`. If the tree's `CLAUDE.md` requires the user's OK for every git write, add a scoped exception there: after a blocked push or MR/PR the user asked for, the fix cycles may commit on the current branch and retry that command. Without it the steps stop to ask and the loop isn't automated.
4. **Test the hook**: run `scripts/test-hook.sh` and expect `failures: 0`. When you change the hook, add a case for the new shape first. The script builds its commands from variables so the live hook doesn't fire on the test run itself (`hooks.md`, "Manual test recipe").
5. **Report** what changed and the test results, verdict first.

## Escape hatch

The block isn't bypassable from inside a session on purpose. If the user explicitly wants to push without the steps, they run the push themselves (`! git push ...`), since `!` commands don't go through hooks.
