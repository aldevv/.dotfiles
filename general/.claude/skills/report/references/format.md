# Closing block format (canonical, shared)

The block a run prints when it finishes: own-work runs (your branch or PR, plus status and
follow-up windows) and review runs (a teammate's PR, comments drafted and never posted). A human
skims about ten of these each morning in a narrow tmux pane that opens at the bottom of the output.
So: top says what happened, bottom says what to do, the very last line is the merge state, the whole block fits one screen (about 30
lines), and nothing is said twice. Every skill that ends a run uses this; no private copies. Hunk
note shape lives in the sibling `diff-note-format.md`.

## Shape

`format-example.md` (next to this file) is the source of truth for layout, order, headings and
column order. Copy it. The rules below cover only what the example can't show.

## Sections: when they print

- Header line (own-work) or verdict line (review), and `Checks:`: always.
- `Files: $D = <dir>`: when anything below points at a file. After it, write `$D/<file>`; use `~`
  and repo-relative paths everywhere else. Never repeat a long absolute path.
- `## Changes`: own-work only. At least one bullet; when nothing changed, `- no code changes this run`.
- `## Feedback`: own-work, only when the run handled PR comments (a feedback payload, a fix request,
  or open threads on the PR). One row per comment, never merged, never dropped.
- `## Findings`: review only. `## Findings: none` when empty.
- `## Prior items`: re-review only, required then.
- `## Calls I made`: only when the run settled a fork itself instead of asking.
- `## Your move`: always, after every other section.
- `Merge:` line: always the very last line of the block, after `## Your move` and a blank line, so the
  merge state is the first thing the eye lands on in a pane that opens at the bottom. Skip it only
  when no PR exists and none is due.

## Header and verdict line

- Own-work: no verdict. The first line is `**<repo>#<n>** · <key fact>` (local commits and branch,
  `pushed`, or `no code changes`). Push state lives in the `Merge:` line and `## Your move`; a
  change that isn't ready says why as `## Your move` item 1.
- Review: one line, one glyph, sentence case, then `· <repo>#<n>` and the key fact: `✅ Approve` | `💬 Comment` | `⛔ Request changes`, the GitHub button you'd click.
  - Approve: no blocker or major open, and (re-review) every prior item fixed or answered.
  - Request changes: at least one blocker or major that must be fixed before merge.
  - Comment: nothing blocking but not approving (only minor, nit, or open questions).
  - Re-review default is approve once prior items are handled. Downgrade only for a real blocker
    or major in the new commits. Don't hold on fixed items, old issues you didn't block on last
    time, or `inferred`/`unverified` concerns (raise those as comments).
- Re-review says so on the verdict line: `re-review of <a>..<b> only (<N> commits)`.

## Facts lines

- `Merge:` is checked live this turn, never from memory: PR state, latest review per reviewer,
  CI, mergeable, unpushed count (`git rev-list --count origin/<branch>..HEAD`). Form:
  `Merge: ✅ ready` or `Merge: ⛔ blocked, <why>`, then `· approved: yes (<logins>)` or
  `· approved: no (waiting on <logins>)`; add `, changes requested by <login>` when true. Approval is
  always shown, never implied by a missing line. Several PRs: one `Merge <repo>#<n>:` line each.
- `Checks:` own-work: test tier (`live` / `mock` / `unit-test` / `none`, with why not live),
  push checklist `<P>/<T>`, lazy-gaps result when the skill runs it. Review: what you ran vs only
  read; never imply you ran what you only read.
- Review `Files:` line also carries `drafts: <N> in <file>, 0 posted`.

## Tables

- Findings and comment tables keep `Sev`, `Status`, `Evidence`, `✓N` as their own columns, plus
  one short `Who` or `Where`. All cells short; no prose in the table.
- Prose goes on numbered note lines under the table, same `#`: location, quote (cut with `…`),
  `→` the fix or the defect, then `✓:` the checks behind ✓N and `Not reproduced: <why>` for any
  runtime claim below `reproduced`. Full quotes live in the PR and in Hunk.
- Evidence and ✓N follow `~/.claude/rules/review.md`. ✓0 only for a trivial nit; never inflate N.
- Sev: `🔴 blocker`, `🟠 major`, `🟡 minor`, `nit`. For someone else's comment use the severity they
  stated, `-` if none. Never invent one.
- Feedback `Status`: `fixed today` (commit this run, needs push), `fixed` (before this run),
  `reply drafted`, `replied`, `partial`, `open`. Status tracks the code, not whether a reply went
  out. A `partial`/`open` row points at the `Your move` item or the call that covers it.
- Findings `Status`: `new` (nobody raised it on GitHub; your own unposted drafts count as new) or
  `on PR` (already raised by a reviewer, bot, or the operator). Check posted threads live first.
- Prior items: one table for both your earlier unposted findings (`Who` = `me, not posted`, never
  `you`) and comments others posted (`Who` = their login). Status = did the new commits fix it.
  An open prior item counts toward the verdict; don't repeat it under Findings.
- Domain packs add per-row extras (e.g. a test tier per fix) at the end of the note line, never as
  a new column.

## Calls I made

`D<n> <call> over <other option>: <why, source> [<evidence>] (asked by <login> | nobody asked,
<what raised it>)`, most consequential first. Each call is already applied. One that needs the
operator becomes a `Your move` item pointing at it: `Decide D1 (I went with <answer>)`.

## Your move

The only to-do list. Numbered, verb first, exact target (command, file, link, login). Blocking
items first; item 1 is bold and is the one thing to do next. Optional items last, marked
`(optional)`. Each line one short sentence; no background.

Pick item 1 from live state:
- Own-work: `Merge it` (approved, green, pushed, no open threads) | `Nothing, wait for <login>'s
  review` | `Push <N> commits: <command>` | `Post the drafted replies: <file>` | `Open the PR` (only
  when no PR exists) | `Decide D<n>` | `<the one blocking item>`. Owed replies are drafted before the
  run ends, never offered.
- Review: approve → `Approve: gh pr review <n> --approve`. Otherwise `Post the <N> new <sev>: <file>`
  when any blocker or major is `new`; else `Nothing new, close the window: waiting on <who/what>`.
  A static-read-only review adds `(optional) Run build and tests before approving`.
- Waiting on another person or team: write the message and where (`msg #<channel>: <topic>`,
  `ask <login>: <topic>`). Find the owner during the run (CODEOWNERS, git log, read-only chat
  search). Never "take it to the owners".
- Nothing owed: `1. **Nothing, waiting on <who>**`.

## Printing

- Print once, as the last thing in the response that ends the run. Later turns answer normally;
  if the merge state changed, end with just the fresh `Merge:` line.
- No prose walkthrough, recap, tool-output dump, or "steps ran differently" list after the block.
  Detail belongs in the run's context file; a skill deviation worth knowing is a `(optional)` item.
- Glyphs (✅ ⛔ 💬 🔴 🟠 🟡) only as status or severity markers, at most one per line. No other emoji.
- Plain words, no em-dashes, no `--` as punctuation (CLI flags are fine).
