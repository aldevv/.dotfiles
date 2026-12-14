---
name: impl
description: Generic "do the work" skill the auto-new-day engine dispatches into a tmux window. Takes a GitHub issue URL (implement it from scratch), a PR URL you authored (address the review feedback), or a PR someone else opened on your issue (assess it, then finish the gaps). Works in the already-checked-out repo, makes the change, and commits locally. NEVER pushes, NEVER opens or comments on a PR, NEVER asks a question mid-run (it writes a blocked note and exits instead), per the auto-new-day local-only contract. Triggers when auto-new-day dispatches "/auto-new-day:impl <url>", or when you run it by hand on a single GitHub issue/PR you want worked locally. A domain pack can ship a more specialized skill and point its profile's bucket_skills at that instead.
argument-hint: <github-issue-or-pr-url> [--no-subagents]
---

# impl

The generic worker the auto-new-day engine hands one item to. It runs inside a dispatched tmux window: the bootstrap has already switched the `gh` account, checked out the right branch, set cwd to the repo, and installed the push/PR guards. Your job is to make the change and commit it locally.

## Contract (inherited from auto-new-day, non-negotiable)

- **NEVER push.** No `git push` in any form. Commits stay on the local branch.
- **NEVER open or comment on a PR.** No `gh pr create` / `gh pr comment` / `gh pr review`. The guards block these; do not work around them.
- **NEVER ask the operator anything.** Search chat, PRs, tickets and docs for any missing fact first (`../../references/window-rules.md`, "Find facts yourself first"). If you are still blocked (ambiguous ask, missing context, a real design decision), write one line to `$AUTO_NEW_DAY_DATE_DIR/dispatch/<ITEM>.blocked.md` saying what you could not do and why, finish whatever you safely can, and exit. No prompts, no `read -p`, no waiting.
- **`--no-subagents`** (flag or `NO_SUBAGENTS=1`): do the work sequentially in this session with a `TaskCreate` list instead of spawning parallel subagents. This is the default under an unattended sweep. It never applies to the self-review in Step 3b, which always runs in isolated agents.

## Step 0. Load project memory

Before touching anything, load the operator memory that governs this repo (it lives outside this plugin, so it's on you to read it): `$HOME/CLAUDE.md` (global) and the nearest ancestor `CLAUDE.md` / `CLAUDE.local.md` walking up from cwd. Then consult their `.claude/lazy/*.md` indices and load a file when its **Read when** trigger matches your current step (build, comment, debug, API call, etc.), not up front. These carry the conventions, guardrails, and per-task references your change must follow.

## Step 1. Figure out what you were handed

The argument is a GitHub URL. Classify it:

- **Issue URL** (`/issues/<n>`) → implement it from scratch. You are on a fresh branch for this issue.
- **PR URL you authored** → address the review feedback on it. You are on the PR branch.
- **PR URL someone else authored** (a teammate or a bot opened it on your issue) → assess whether it actually completes the issue and works, then finish the missing pieces as local commits on the PR branch.

Read it: `gh issue view <url> --json title,body,labels,comments` or `gh pr view <url> --json title,body,headRefName,reviews,comments,files`. For a PR, also read the unresolved review threads (`gh api --paginate repos/<o>/<r>/pulls/<n>/comments` + the GraphQL `reviewThreads` query for resolved/outdated state) and the diff (`gh pr diff <url>`).

## Step 2. Understand before changing

- Read the issue/PR body and acceptance criteria. Read the surrounding code the ask touches. Match the repo's existing conventions.
- For a review-feedback PR: for each human comment and CHANGES_REQUESTED point, decide the concrete fix. For each unresolved bot finding, first judge real-vs-false-positive; fix the real ones, and list the false positives in the closing block's `## Calls I made` (do not post anything).
- For an assess-a-foreign-PR: build + test it, check it against the issue's acceptance criteria, and list what is missing before you touch anything.
- **Before writing any code, check whether the ask is already done on the current default branch.** Grep the touched function/file for the requested change, and run `gh pr list --state merged --search "<keywords>" --limit 10` in this repo. A second ticket can report the same symptom independently and land on a different team; if a merged PR already covers it, stop and write the blocked note (Step 4's `.blocked.md`, or tell the operator interactively) naming that PR instead of implementing a duplicate. Re-run this check on a resumed PR too — a stale branch you're now fixing conflicts on may be stale precisely because someone else's fix already merged; check what merged there before treating the conflict as routine.

## Step 3. Do the work

- Make the smallest change that satisfies the ask. Follow the repo's style and tests.
- Run the repo's build + tests if they exist and are cheap; verify the change does what the issue asked (do not just assume). Fix what you broke.
- Preserve any foreign commits already on the branch, do not rebase them away.

## Step 3b. Isolated self-review before committing

You wrote the change, so you don't review it. Follow `../../references/review-isolation.md` (resolve it from this skill's base directory):

- Spawn ONE fresh reviewer agent with only: `git diff <base>...HEAD` plus the working-tree diff, the changed-file list most-changed first, the issue/PR text, the project rules you loaded in Step 0, and the top 20 entries of the nearest `.claude/review-examples/severe.md`. It reviews the changed files first and cites a changed line for every finding.
- Spawn 2 separate validator agents per BLOCKER/MAJOR finding (3 under `--no-subagents` passes, each a fresh agent), each given only the claim, `file:line`, diff path and check to run. A finding is kept only when 2 of them agree. Fix the findings that validate and re-run the build/tests.
- Record severe items in the severe-examples file (reference section 5): own BLOCKER/MAJOR findings that survived validation, plus any review item on our PR that a human or bot marked severe and you judged real and fixed (`source: <login>`).
- If you are running inside a subagent and can't spawn, skip the agents, review inline, mark findings `not isolated` and write `isolation: none` on the closing block's `Checks:` line.

## Step 4. Commit locally, then stop

- Commit with a clear message describing the change. Do NOT push. Do NOT open/refresh a PR.
- Write the completion manifest so a same-day re-dispatch fast-paths instead of redoing the work: `"$AUTO_NEW_DAY_SCRIPTS_DIR/dispatch-done.sh" write --key <ITEM> --outcome <done|partial> --reason "<one line>"` (the bootstrap exports `$AUTO_NEW_DAY_SCRIPTS_DIR`, `$AUTO_NEW_DAY_DATE_DIR`, and the item key).
- End with the own-work closing block from `~/.claude/skills/report/references/format.md` (layout in `format-example.md`). It is what the operator reads in the morning; the diff is on the local branch for them to review and push.

## When you cannot proceed

Write `$AUTO_NEW_DAY_DATE_DIR/dispatch/<ITEM>.blocked.md` with one line on the blocker, do whatever is safely doable (e.g. partial commit + note), record `--outcome partial`, and exit cleanly. The operator handles blockers when they sit down.
