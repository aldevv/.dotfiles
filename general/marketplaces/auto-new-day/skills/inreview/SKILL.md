---
name: inreview
description: Flow for the inreview bucket (your own PRs in review). Launched by the auto-new-day sweep, not typed by hand. With --body-file it runs an in-review window (rtm-window.sh); otherwise it runs the profile's bucket_skills.inreview worker with the args unchanged. The worker skill does the domain work.
argument-hint: '--window <w> --body-file <f> [--status-file <f>] | [--worker <slash>] <worker args>'
---

# inreview flow

Pick the mode from the args, once:

- `--body-file <f>` given: **review-window mode** (below).
- otherwise: **worker mode**. Follow [`../../references/flow-worker.md`](../../references/flow-worker.md) (`~/marketplaces/auto-new-day/references/flow-worker.md`) with bucket `inreview`.

## Review-window mode

The in-review window for `--window <w>`: an own open PR on its branch. Every rule in [`../../references/window-rules.md`](../../references/window-rules.md) (`~/marketplaces/auto-new-day/references/window-rules.md`) applies; read it first. `<BODY>` there is the `--body-file` value, `<STATUS>` the `--status-file` value.

Read `<BODY>`, then work through this PR on your own without asking me anything:

1. Pull the live state with gh: reviews, CI, merge state, every unresolved non-outdated review thread. Run the outside-work check from window-rules.md (PR open more than 7 days), and list any missing outside work as a `## Your move` item per its rules.
2. For each open thread, quote the reviewer ask and my last reply, then check the code at HEAD: if my reply promised a change that is not in the code, or the ask is still unaddressed, fix it, run the tests and lint, and commit locally.
3. Flag stale blockers in plain words, for example a bot CHANGES_REQUESTED that a later bot run superseded, a failing check that is an infra flake (rerun it with `gh run rerun --failed`), or a conflict with the base branch (merge it locally and resolve).
4. Draft, never post, replies only to threads that still need a real answer (a reviewer question, a partial fix, or pushback) by invoking the add-comment skill (Skill tool, args start with `draft-only`). Its draft file under `/tmp/add-comment-drafts-<repo>-<pr>-*.md` opened in the qa pane with `~/.claude/skills/qa/scripts/open-qa-pane.sh` (it must print `opened pane` or `reused pane`) is the only accepted output: never hand-write drafts into the report folder or chat, and a window that ends without the pane having opened is incomplete. Never draft a top-level re-review ping or a recap of what changed: reviewers see new commits themselves. If no thread needs a reply, draft nothing.

Never push, post, resolve threads, or merge; those stay my call. Reviews can land after this window starts (a pending review stays invisible until it is submitted), so before answering any later question here about comments, threads, approvals, or merge readiness, re-pull the live state with the show-comments skill; never answer from the opening snapshot.

Report with the closing block, keep the run-and-verify page current (window-rules.md), then wait for me.
