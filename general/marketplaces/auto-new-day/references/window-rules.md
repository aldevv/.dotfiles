# Window rules (in-review and follow-up windows)

Shared by `/auto-new-day:inreview` and `/auto-new-day:inprogress` in review-window mode (the windows `scripts/rtm-window.sh` opens with `--body-file`). Every rule here binds the window for its whole life, not only the first turn. In the text below, `<BODY>` is the `--body-file` value and `<STATUS>` the `--status-file` value.

## Work on your own

Work autonomously end to end and do not ask me anything or wait for my approval. Resolve open questions yourself. Pull the live PR state with gh (reviews, CI, merge state, open threads) instead of trusting the body file.

## Stop before push, PR create, merge

Stop only before git push, gh pr create, and gh pr merge. Those stay my call.

## Hooks never block a sweep agent

**CRITICAL:** Never create a hook that blocks an agent in an auto-new-day sweep or window (`deny`, `ask`, exit 2). A check hook reports its finding through `additionalContext`; the agent decides whether it is real and fixes it in a follow-up commit, and pushing, fixing locally, then pushing again is fine. The push, PR-create, post and merge gates above are the only blockers.

## Status sidecar

When `--status-file` is given: the sweep status table and recommended actions are in `<STATUS>`.

## Outside-work check (PR open more than 7 days)

When a PR exists: check how long the PR has been open (`gh pr view --json createdAt`). Open more than 7 days is a flag, not a rule, that work outside this repo may be missing: read the ticket and its comments, the reviewer threads, and every PR linked to the ticket in other repos, then say which outside work is needed, which is done (merged), and which is missing, and whether that explains why the PR is still open. If no outside work is needed, leave it out of the report entirely: no section, no line saying there is none.

## Duplicate-work check (every PR window)

Before anything else, search for another PR that already covers the ticket: open and merged PRs on the same ticket id, files or symbols (by anyone), plus the PRs linked from the ticket and from chat threads about it. Compare diffs. A PR by someone else that fixes the same thing, especially one opened earlier or a superset of yours, is the first line of the report and `## Your move` item 1: name it, say who owns it, and recommend closing or rebasing yours. Never draft a reply that points a reviewer at your PR when another one already covers the fix.

## Find facts yourself first

A fact the run needs (a sign-off, whether a ticket exists, who owns something, what a team decided) is never an operator task until a read-only search of chat, PRs, tickets and docs came back empty, including threads the operator already started (read the replies). Cite what you found. Only after an empty search do you propose what is needed and draft it to the right place (next sections). The operator is asked only for what only they hold: a preference, a credential, a go-ahead.

## The decision is mine: list it as a `## Your move` item

Whether missing outside work must land before this PR merges or can follow in a later ticket is my decision, not yours: never call it non-blocking or settle it. List each as a `## Your move` item (format.md): the work, what users get if this PR merges without it, the options.

## Closing block

Your only report is the closing block from `~/.claude/skills/report/references/format.md` (own-work kind; layout in `format-example.md` next to it), printed once, ending with the `Merge:` line from `~/.claude/skills/report/scripts/merge-state.sh` and then the PR link(s). On a later answer that changes the merge state, end with just the fresh `Merge:` line.

## Blockers that wait on someone else

When a blocker waits on someone else (a sign-off, a verification, an answer from a person or team), first search for the answer (previous section). If it is still missing, do not stop at naming it: find who to ask and where (read-only chat search, past PRs on the same thing, CODEOWNERS, who handled it last time) and save a ready-to-paste message to a file in the item folder (`~/.claude/skills/report/scripts/report-path.sh --dir <TICKET>`, e.g. `message-<person>.md`). The `## Your move` item names the channel, the person and that file's full `~` path; no code block in the closing block. Write the draft like a senior engineer: sentence case, plain, at most two short paragraphs, full URLs for PRs and tickets, no stats or bullet structure, no lowercase chat voice, and never name the reviewer who raised it. Example: Hi @<person>, <PR URL> needs a security review before merge. It runs the <name> connector under the shared <role>, the same setup we used for <earlier connector> in <month>, which never got a formal sign-off. Are you comfortable approving the shared role for both, or would you prefer we split them into dedicated roles first? That work is tracked in <ticket URL>.

## Keep the run-and-verify page current

Keep the run-and-verify page at `<BODY>` current: whenever you commit or verify something, rewrite its How to run and verify section (where, setup, the exact commands with an expect line holding what you actually saw, how to see the old behavior on the base commit, what is not verified and why) and leave everything from the `---` line down untouched.
