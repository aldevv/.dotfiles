

How to validate (do every step that applies, skip with a reason when it doesn't):

1. **Load the rules.** Read `<tree>/CLAUDE.md`, the repo's own `CLAUDE.md` / `CLAUDE.local.md`, and every `<tree>/.claude/lazy/*.md` whose "Read when" trigger matches this change. Find the repo's row in `<tree>/.claude/work-hooks/repos.md` (stack, default branch, CI jobs).
2. **Find the intent.** Take the ticket id from the branch or commit messages and read the ticket the way the tree's lazy rules describe. Read the MR/PR description if one exists. Write down the acceptance criteria you will check.
3. **Run what can run.** Use the repo's own test commands (Makefile, tox, pytest, go test, npm test). When dependencies can't install locally, use the latest CI pipeline for this branch and say which commit it ran on.
4. **Check runtime behavior with real evidence** when the change touches a running system: the log, trace and database sources the tree's lazy rules list, and job logs. A behavior claim needs a reproduction, not a source read.
5. **Check team decisions.** Search chat read-only for the ticket id and the repo or app name. Flag anything the change contradicts.
6. **Check the codebase pattern.** The change should follow how sibling code and sibling repos do the same job.

Report a table: check, result, evidence (`reproduced` / `cited` / `traced` / `inferred` / `unverified` with the reason). Then the final verdict line.

Print `VALIDATION: PASS` only when no check found a defect and every acceptance criterion has evidence at `traced` or stronger (`reproduced` for a criterion about runtime behavior). With no ticket and no goal in the caller context there is nothing to check against, so that is a FAIL. An acceptance criterion left at `inferred` or `unverified` is a FAIL: name it in the verdict. A check the change doesn't touch (no runtime system, no chat history) can be skipped with a reason and doesn't fail the run. Otherwise print `VALIDATION: FAIL - <the most important reason>`.

You run in `dontAsk` mode: a denied tool call means that tool isn't allowed here, so use a listed alternative and don't retry it.
