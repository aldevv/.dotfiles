# Where memory goes

Pick the home before the file. Each home loads at a different moment and costs context differently. R-numbers point at the sourced rubric (`~/.local/share/claude-best-practices/rubric-base.md`).

## Ask these in order

1. Must it hold every time, with no room for the model to forget or judge it inapplicable? Hook or permission rule.
2. Is it a procedure or recipe (steps, commands, a checklist for one kind of task)? Skill.
3. Is it a constraint that must hold whenever a certain kind of file is edited? Path-scoped rule.
4. Is it reference or a gotcha needed only in some sessions? Lazy file, if something will actually read it.
5. Is it personal to one project on this machine? `CLAUDE.local.md`.
6. Must it shape every turn in this project? `CLAUDE.md`.
7. Can Claude work it out from the code, or will it never come up again? Don't save it.

## Decision table

| Home | Put here | Keep out | Loads | Budget |
|---|---|---|---|---|
| Hook, or `permissions.ask`/`deny` | Must-hold guards: no push, no posting comments, no merge, no secrets written to memory files | Preferences the model can weigh | Every matching tool call, model-independent (R10, R52, R64) | Keep the set small; delete hooks that only enforce taste (R53) |
| Skill (`SKILL.md`) | Procedures, recipes, multi-step workflows, checklists for one task type | Rules that must hold outside that task | Body on invoke; only the description is paid every session (R9) | Body under 500 lines, detail in `references/` (R26). Description is the trigger, key use case first, short (R24, R25); the whole listing shares one char budget, so long descriptions push others out |
| Path rule (`.claude/rules/*.md` with `paths:`) | Constraints true on every edit of matching files ("handlers return typed errors") | Recipes, how-to steps, history | When Read/Write/Edit touches a matching file, not on intent (R5, R7) | About 8k chars per file. Globs stack: every rule matching one file loads together, so avoid two rules on the same glob |
| Rule with no `paths:` | Short always-on personal rules | Anything topic-specific | At launch, like CLAUDE.md (R6) | Counts toward the always-loaded budget |
| Lazy file (`.claude/lazy/*.md`) | Reference notes, gotcha lists, lookup tables loaded on demand | Procedures (make a skill), must-holds (make a hook) | Only when the model decides to read it from the index trigger (R17) | Trigger must name an observable signal (path, command, phrase) |
| `CLAUDE.local.md` | Personal, gitignored, per-project gotchas | Secrets, keys, tokens; session logs; team standards (R15) | At launch when the session starts in that directory or below (R12) | Short; non-derivable facts only |
| `CLAUDE.md` | What must hold every turn and Claude can't infer: exact check commands, misleading spots, unrecorded decisions (R1) | Architecture or file layout (R4), logs, long notes, one repo's or one person's rules in a shared file | At launch, survives compaction (R16) | Under about 200 lines (R2) |
| Nowhere | Facts the code, `git log`, or a grep answers; one-off events | | | |

## Anti-patterns

- **Secrets in memory.** API keys, tokens, passwords in any CLAUDE file get loaded into every session and copied into transcripts. Save a pointer (password-manager item name, `.envrc` var name), never the value.
- **Logs in CLAUDE files.** A session log or investigation diary in a CLAUDE slot costs every turn. Keep the gotchas, move the log to `docs/` or delete it.
- **Recipes in path rules.** A path rule loads on every matching edit; step-by-step recipes there inflate every edit. Recipes go in skills.
- **Overlapping rules on one glob.** Several rules matching the same file all load at once. Merge them into one constraint file.
- **Stubs and symlinks in lazy dirs.** A lazy file that only says "see X", or a symlink to a rule, adds index noise and gets scanned by reminder hooks. Point the index at the real file and delete the stub.
- **Person- or project-specific rule in a shared file.** A note about one reviewer or one repo in a workspace-wide CLAUDE.md loads for everyone. Put it in that repo's `CLAUDE.local.md`, a path rule on that repo, or the skill that handles that work.
- **Procedures as lazy files nobody reads.** Lazy triggers are prose; nothing forces the read before the command runs. A procedure that must run before a command becomes a skill (description names the command), plus a hook if missing it is costly.
- **CRITICAL inflation.** Stacked CRITICAL/NEVER/MUST makes the model over-apply everything (R11). A rule that truly can't bend becomes a hook or ask rule; otherwise write it plainly.
- **Prose-only must-holds.** "Never push" written only in CLAUDE.md is guidance the model may skip. Back it with `permissions.ask` or a PreToolUse hook (R10, R64).

## Spot examples

| Lesson | Home |
|---|---|
| "Never run `git push` without asking" | `permissions.ask: ["Bash(git push *)"]` in settings; a one-line note in CLAUDE.md is optional |
| "Release steps: bump version, tag, update changelog, open PR" | Skill whose description names the release command |
| "Every handler in `api/` validates input before the DB call" | Path rule with `paths: ["api/**"]` |
| "The vendor returns 200 with an empty body on rate limit" | Lazy file on that client, or the repo's `CLAUDE.local.md` if only one repo uses it |
| "Test account password is X" | Nowhere in memory. Password manager, then a pointer |
| "Run `make check` before calling work done" | `CLAUDE.md` of that repo |
| "The `utils/` folder holds helpers" | Nowhere; Claude reads the tree |
| "Today the build broke because of a stale cache" | Nowhere, unless it recurs; then a gotcha bullet |

Verify after moving things: `/context` or an `InstructionsLoaded` hook shows what actually loaded (R22).
