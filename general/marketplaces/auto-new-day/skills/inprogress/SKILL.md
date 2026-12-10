---
name: inprogress
description: Flow for the inprogress bucket (your assigned work in progress). Launched by the auto-new-day sweep, not typed by hand. With --body-file it runs a follow-up window for an item a prior sweep already worked (rtm-window.sh); otherwise it runs the profile's bucket_skills.inprogress worker (label-routed map form supported) with the args unchanged. The worker skill does the domain work.
argument-hint: '--window <w> --body-file <f> [--status-file <f>] | [--worker <slash>] <worker args>'
---

# inprogress flow

Pick the mode from the args, once:

- `--body-file <f>` given: **review-window mode** (the follow-up window, below).
- otherwise: **worker mode**. Follow [`../../references/flow-worker.md`](../../references/flow-worker.md) (`~/marketplaces/auto-new-day/references/flow-worker.md`) with bucket `inprogress`.

## Review-window mode (follow-up window)

The follow-up window for `--window <w>`: an in-progress item a prior sweep already worked, on its branch. Every rule in [`../../references/window-rules.md`](../../references/window-rules.md) (`~/marketplaces/auto-new-day/references/window-rules.md`) applies; read it first. `<BODY>` there is the `--body-file` value, `<STATUS>` the `--status-file` value.

Read `<BODY>` for the ticket and how to verify it (and `<STATUS>` for the status and recommended actions, when given); local changes are in the Hunk pane to your right. Work autonomously end to end and do not ask me anything or wait for my approval: pull the live PR state with gh (reviews, CI, merge state, open threads) instead of trusting the body file.

1. When a PR exists: run the outside-work check from window-rules.md (PR open more than 7 days), and list any missing outside work as a Decide item per its rules.
2. Then re-read the ticket and its comments, resolve open questions yourself (which repo or connector the customer runs, whether another PR already covers it), run the live checks, tests, lint, and the pre-PR review skills, fix what they find, and commit locally.
3. Stop only before git push, gh pr create, and gh pr merge.

Report with the closing block and keep the run-and-verify page current (window-rules.md).
