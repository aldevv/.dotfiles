---
name: inprogress
description: Flow for the inprogress bucket (your assigned work in progress). Launched by the auto-new-day sweep, not typed by hand. With --body-file it runs a follow-up window for an item a prior sweep already worked (rtm-window.sh); otherwise it runs the profile's bucket_skills.inprogress worker (label-routed map form supported) with the args unchanged. The worker skill does the domain work.
argument-hint: '--window <w> --body-file <f> [--status-file <f>] | [--worker <slash>] <worker args>'
---

# inprogress flow

Pick the mode from the args, once:

- `--body-file <f>` given: **review-window mode** (the follow-up window, below).
- otherwise: **worker mode**. First mark the ticket as started (below), then follow [`../../references/flow-worker.md`](../../references/flow-worker.md) (`~/marketplaces/auto-new-day/references/flow-worker.md`) with bucket `inprogress`.

## Mark the ticket as started (worker mode)

A ticket dispatched here can still be `Todo` (the operator picked it, or the sweep's `todo_fallback`). When `$AUTO_NEW_DAY_TICKET` is set and the ticket lives in Linear, `get_issue` it. If its status type is `unstarted`, call `save_issue` with exactly `{id: <ticket>, state: "In Progress"}`, nothing else (no assignee, no labels), then `get_issue` again and confirm the status changed. The gate allows this one move for the window's own ticket only. Any other status (`backlog`, `triage`, already started, in review) is left alone. If the move is refused or doesn't stick, put one line about it in the closing block and carry on with the work; never stop or ask over it.

## Review-window mode (follow-up window)

The follow-up window for `--window <w>`: an in-progress item a prior sweep already worked, on its branch. Every rule in [`../../references/window-rules.md`](../../references/window-rules.md) (`~/marketplaces/auto-new-day/references/window-rules.md`) applies; read it first. `<BODY>` there is the `--body-file` value, `<STATUS>` the `--status-file` value.

Read `<BODY>` for the ticket and how to verify it (and `<STATUS>` for the status and recommended actions, when given); local changes are in the Hunk pane to your right. Work autonomously end to end and do not ask me anything or wait for my approval: pull the live PR state with gh (reviews, CI, merge state, open threads) instead of trusting the body file.

1. When a PR exists: run the outside-work check from window-rules.md (PR open more than 7 days), and list any missing outside work as a `## Your move` item per its rules.
2. Then re-read the ticket and its comments, resolve open questions yourself (which repo or connector the customer runs, whether another PR already covers it), run the live checks, tests, lint, and the pre-PR review skills, fix what they find, and commit locally.
3. Stop only before git push, gh pr create, and gh pr merge.

Report with the closing block and keep the run-and-verify page current (window-rules.md).
