# Closing block format (canonical, shared)

The block a run prints when it finishes: own-work runs (your branch or PR, plus status and
follow-up windows) and review runs (a teammate's PR, comments drafted and never posted). A human
skims about ten of these each morning in a narrow tmux pane that opens at the bottom of the output.
So: top says what happened, bottom says what to do, the merge state and the PR links are the last lines, and the whole
block fits one screen. Every skill that ends a run uses this; no private copies. Hunk note shape
lives in the sibling `diff-note-format.md`.

## Shape

`format-example.md` (next to this file) is the source of truth for layout, order, headings, columns
and the quiet cases. Copy it. The rules below cover what the examples can't show.
`/report format` opens the examples; `format-example.pdf` is the rendered copy.

## Item folder and evidence

Each item (ticket or reviewed PR) gets one folder per day, from
`~/.claude/skills/report/scripts/report-path.sh --dir <TICKET>`:

```
~/reports/<date>/[<status>/]<TICKET>-<slug>/
  closing.md        the block as printed (saved by the closing-hook Stop hook)
  report-<N>.md     /report notes
  evidence/<NN>-<name>.<log|json|png>   what each check actually ran and saw, numbered in order
```

Save every check a row or `Checks:` relies on with
`~/.claude/skills/report/scripts/evidence.sh <TICKET> <name> -- <command>` (keeps the command, output
and exit code) or `--file <path>` (screenshot, response body). `/report open` shows `closing.md` in mdp.

## When a section prints

- Header line (own-work) or verdict line (review), `Checks:` and `Files:`: always. `Files:` names
  the item folder as a full `~` path, once; other lines point into it by relative path
  (`evidence/02-live-sync.log`). Drafts and other files outside it get their full `~` path.
- `## Validation`: when any review or validation run this work failed, first section after `Files:`.
  One row per run, oldest first and numbered, columns `Run | Commit | Where | Result`. `Where` is `pushed`, `on the PR`
  or `only on this machine`; a failed row says in plain words what broke, and the fix is the next
  row's commit. A later PASS never replaces the FAIL: the reader has to see found, fixed, passed.
  When the last passing commit is not on the PR, the header says so: `PR still has the failing
  <sha>, fix not pushed`.
- `## Changes`: own-work only, at least one bullet (`- no code changes this run` when none).
- `## Feedback`: own-work, only when the run handled PR comments. One row per comment.
- `## Findings`: review only (`## Findings: none` when empty). `## Prior items`: re-reviews only.
- `## Calls I made`: only when the run settled a fork itself instead of asking.
- `## Your move`, then a blank line, then `Merge:` (a blank line between several), then the links
  as the very last lines: one `- PR: <full url>` bullet per PR, or `- Repo: <url>/tree/<branch>`
  when no PR exists yet. Skip `Merge:` only when no PR exists and none is due; the links always print.

It is read as rendered markdown (Claude's pane, mdp), so lines without a blank line between them
merge: `Checks:` and `Files:` are bullets under the header, a blank line follows every table, and
note lines are a numbered list using the row numbers.

Use the reader's words: no labels made up during the run (`D1`, `finding 3`, `$D`, `5/6`). Say
what the thing is, in a few words, where it is used.

## Header, verdict and facts

- Own-work header: `**<repo>#<n>** · <key fact>` (local commits and branch, `pushed`, or
  `no code changes`). Whether to push is `## Your move` item 1.
- Review verdict: the GitHub button you'd click, `✅ Approve`, `💬 Comment` or `⛔ Request changes`,
  then `<repo>#<n>` and a key fact. Request changes needs a blocker or major that must be fixed
  first; a re-review approves once prior items are handled and names the range it read
  (`re-review of <a>..<b> only (<N> commits)`).
- `Checks:` says what ran and what was only read, each with its evidence file. Own-work adds the
  test tier (`live`, `mock`, `unit-test`, `none`, with why not live) and the push checklist result
  in words (`push checklist: 5 of 6 passed, failed: <item>`).
- `Merge:` is the output of `~/.claude/skills/report/scripts/merge-state.sh <pr> --repo-dir <checkout>`
  (add `--named` for several PRs), run this turn after any push. Print it as is.
  The verdict follows GitHub (`mergeStateStatus`, `reviewDecision`) plus unpushed commits, CI red,
  conflicts and changes requested. Open threads gate it only when the repo requires them resolved.
  Otherwise they ride along after the approval as `N open threads, 0 blockers, 0 high, 0 medium,
  1 low (resolving not required)`, counted from the severity word in each thread's first comment
  (`blocker`, `high`/`major`, `medium`, `low`/`minor`/`nit`/`suggestion`; none found: `N unrated`).
  So the line says which open threads matter without opening the PR.
  A draft PR leads the line with `**DRAFT**` and the command that removes it. The header then also
  says `draft PR`, and `## Your move` has an item `Remove the draft: <that command>`, with what must
  happen first, if anything.

## Tables

- Columns `#`, `Sev`, `Status`, `Evidence`, plus one short `Who` or `Where`. Prose goes on numbered
  note lines under the table: location, quote cut with `…`, `→` the fix or defect, then
  `checked: <evidence file or command>` and, below `reproduced`, `Not reproduced: <why>`.
- Evidence is the strongest check behind the row (`~/.claude/lazy/review.md`): `reproduced` (ran
  it, output saved), `cited` (doc or spec, linked), `traced` (read the code path), `inferred`,
  `unverified`. In `## Feedback` it describes how the fix or the reply's claim was checked; in
  `## Findings`, how the defect was.
- Sev, by example:
  - `🔴 blocker`: wrong behavior or data/security impact on a real path. A pagination loop that
    drops the last page; a token written to a log.
  - `🟠 major`: a real defect on a narrower path, or a rule break that will bite. A 5xx swallowed
    so the job reports success; a new required permission with no docs.
  - `🟡 minor`: correct today but fragile or misleading. An error message missing the operation
    name; a magic string a loaded rule says should be a constant.
  - `nit`: style only, and only when asked for.
  - Someone else's comment keeps the severity they stated, `-` if none.
- Feedback `Status`: `fixed today`, `fixed` (before this run), `reply drafted`, `replied`,
  `partial`, `open`. It tracks the code, not whether a reply went out. Findings `Status`: `new`
  (not on GitHub yet; your unposted drafts count) or `on PR`. Prior items: did the new commits fix it.

## Calls I made and Your move

- A call: `- <call> over <other option>: <why, source> (asked by <login> | nobody asked, <what raised it>)`,
  already applied. One that needs the operator becomes a `## Your move` item named by its gist.
- `## Your move` is the only to-do list: numbered, verb first, exact target (command, `~` path,
  link, login), one short sentence each, optional items last. Item 1 is bold and acts on the first
  blocker on the `Merge:` line, e.g. the push command, the drafted replies' path, a decision,
  `Merge it`, or `Nothing, waiting on <login>`. Blocked on someone else (a prod query, access, an
  approval from another team): never "someone with X needs to Y". Find the owner during the run
  (CODEOWNERS, `git log` on the file, read-only Slack search for the topic's channel), write the
  message to `message-<channel-or-person>.md` in the item folder, and the item reads
  `Send ~/…/message-<dest>.md to #<channel> (cc @<person>)`. `check-block.py` rejects an unnamed owner.

## Printing

- Print once, as the last thing in the response that ends the run; nothing after it. A later turn
  that changes the merge state ends with just a fresh `Merge:` line.
- Glyphs (✅ ⛔ 💬 🔴 🟠 🟡) only as status or severity markers. Plain words, no em-dashes.
