# Closing block: what it looks like

The last thing a finished run prints. Top: what happened. Bottom: what you do now, then the merge state as the very last line.
`<...>` is a placeholder. Sections with nothing in them are left out.

## Own-work (your branch or PR; also status and follow-up windows)

```
**<repo>#<n>** · 2 local commits on <branch>
Checks: tested mock (<why not live>) · checklist 5/6 · lazy-gaps: 1 rule added
Files: $D = <short dir>

## Changes
- <what changed>, so <why> (`<file>:<line>`)
- <what changed>, so <why> (`<file>:<line>`)

## Feedback: 1 fixed, 1 reply drafted, 1 open
| # | Sev      | Status        | Evidence   | ✓N | Who     |
|---|----------|---------------|------------|----|---------|
| 1 | -        | fixed today   | reproduced | ✓2 | <login> |
| 2 | 🟡 minor | reply drafted | cited      | ✓1 | <login> |
| 3 | 🟠 major | open          | traced     | ✓1 | <bot>   |
1 `<file>:<line>` "<quote, cut with …>" → <what changed>
2 `<file>:<line>` "<quote>" → reply: <gist>
3 `<file>:<line>` "<quote>" → not fixed: <why>, see D1

## Calls I made
D1 <call> over <other option>: <why, source> [cited] (asked by <login>)
D2 <call> over <other option>: <why> [traced] (nobody asked, <what raised it>)

## Your move
1. **Decide D1** (I went with <answer>)
2. Push 2 commits: `git push origin HEAD:<branch>`
3. Post the reply: $D/<drafts>.md
4. (optional) <short item, exact target>

Merge: ⛔ blocked, unpushed commits, then review · approved: no (waiting on <login>)
```

Two PRs in one run: one `Merge:` line per PR, `Merge <repo>#<n>: ...`, all at the end.

## Review (a teammate's PR; comments drafted, never posted)

```
**⛔ Request changes** · <repo>#<n> · re-review of <a>..<b> only (3 commits)
Checks: ran <build/tests/repro> · only read <what>
Files: $D = <short dir> · drafts: 1 in $D/<drafts>.md, 0 posted

## Findings: 1 major, 1 minor
| # | Sev      | Status | Evidence | ✓N | Where         |
|---|----------|--------|----------|----|---------------|
| 1 | 🟠 major | new    | traced   | ✓2 | `<file>:<ln>` |
| 2 | 🟡 minor | on PR  | inferred | ✓1 | `<file>:<ln>` |
1 <one-phrase defect> ([docs](<url>)). ✓: <check>, <check>. Not reproduced: <why>
2 <one-phrase defect>, raised by <login>. ✓: <check>

## Prior items: 2 fixed, 0 open
| # | Sev      | Status | Evidence | ✓N | Who              |
|---|----------|--------|----------|----|------------------|
| 3 | 🟠 major | fixed  | traced   | ✓1 | me, not posted   |
| 4 | -        | fixed  | cited    | ✓1 | <login>          |
3 "<my prior finding>" → <what the new commits changed>
4 "<their comment>" → <what changed>

## Your move
1. **Post the 1 new major:** $D/<drafts>.md
2. (optional) Run build and tests before approving: `<command>`

Merge: ⛔ blocked, finding 1 · approved: no
```
