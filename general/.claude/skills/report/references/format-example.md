# Closing block: what it looks like

The last thing a finished run prints. Top: what happened. Bottom: what you do now, then the merge
state, then the link to each PR as the very last lines. `<...>` is a placeholder. Sections with nothing in them are left out.

## Own-work (your branch or PR; also status and follow-up windows)

```
**<repo>#<n>** · 2 local commits on <branch>

- Checks: mock e2e (evidence/01-mock-sync.log; <why not live>) · push checklist: 5 of 6 passed, failed: <item>
- Files: ~/reports/<date>/inreview/<TICKET>-<slug>/ · saved 1 rule to <lazy file>

## Changes
- <what changed>, so <why> (`<file>:<line>`)
- <what changed>, so <why> (`<file>:<line>`)

## Feedback: 1 fixed, 1 reply drafted, 1 open
| # | Sev      | Status        | Evidence   | Who     |
|---|----------|---------------|------------|---------|
| 1 | -        | fixed today   | reproduced | <login> |
| 2 | 🟡 minor | reply drafted | cited      | <login> |
| 3 | 🟠 major | open          | traced     | <bot>   |

1. `<file>:<line>` "<quote, cut with …>" → <what changed>. checked: evidence/02-unit-tests.log
2. `<file>:<line>` "<quote>" → reply: <gist>. checked: [docs](<url>)
3. `<file>:<line>` "<quote>" → not fixed: <why>, see Calls I made. checked: `<file>:<line>`

## Calls I made
- <call> over <other option>: <why, source> (asked by <login>)

## Your move
1. **Push: `git push origin HEAD:<branch>`**
2. Post the reply to <login>: ~/<path>/<drafts>.md
3. Decide <gist of the call> (went with <answer>)
4. (optional) <short item, exact target>

Merge: ⛔ blocked, 2 unpushed commits, no approval · approved: no (waiting on <login>) · 1 open thread, 0 blockers, 0 high, 0 medium, 1 low (resolving not required)

- PR: https://github.com/<owner>/<repo>/pull/<n>
```

## Review (a teammate's PR; comments drafted, never posted)

```
**⛔ Request changes** · <repo>#<n> · re-review of <a>..<b> only (3 commits)

- Checks: ran <tests> (evidence/01-tests.log) · only read <what>
- Files: ~/reports/<date>/inreview-others/review-<repo>-<n>/ · drafts: 1 in ~/<path>/<drafts>.md, 0 posted

## Findings: 1 major, 1 minor
| # | Sev      | Status | Evidence | Where         |
|---|----------|--------|----------|---------------|
| 1 | 🟠 major | new    | traced   | `<file>:<ln>` |
| 2 | 🟡 minor | on PR  | inferred | `<file>:<ln>` |

1. <one-phrase defect> ([docs](<url>)). checked: `<file>:<ln>` → `<file>:<ln>`. Not reproduced: <why>
2. <one-phrase defect>, raised by <login>. checked: diff only

## Prior items: 2 fixed, 0 open
| # | Sev      | Status | Evidence | Who            |
|---|----------|--------|----------|----------------|
| 3 | 🟠 major | fixed  | traced   | me, not posted |
| 4 | -        | fixed  | cited    | <login>        |

3. "<my prior finding>" → <what the new commits changed>
4. "<their comment>" → <what changed>

## Your move
1. **Post the new major, <gist>: ~/<path>/<drafts>.md**
2. (optional) Run build and tests before approving: `<command>`

Merge: ✅ ready · approved: no (waiting on <login>)

- PR: https://github.com/<owner>/<repo>/pull/<n>
```

The review's own opinion lives in the verdict line and item 1. `Merge:` is the live GitHub state
from `merge-state.sh`, so it can read `ready` while you still request changes.

## Short cases (nothing to report)

Approve:
```
**✅ Approve** · <repo>#<n> · <N> files, no blocker or major

- Checks: ran <tests> (evidence/01-tests.log) · only read <what>
- Files: ~/reports/<date>/inreview-others/review-<repo>-<n>/

## Findings: none

## Your move
1. **Approve: `gh pr review <n> --approve`**

Merge: ⛔ blocked, no approval · approved: no (waiting on <you>, <login>)

- PR: https://github.com/<owner>/<repo>/pull/<n>
```

Nothing owed, two PRs:
```
**<repo>#<n>** · pushed, no code changes this run

- Checks: none (nothing new to test)
- Files: ~/reports/<date>/inreview/<TICKET>-<slug>/

## Your move
1. **Nothing, waiting on <login>'s review**

Merge <repo>#<n>: ⛔ blocked, no approval · approved: no (waiting on <login>)

Merge <other-repo>#<m>: ✅ ready · approved: yes (<login>)

- PR: https://github.com/<owner>/<repo>/pull/<n>
- PR: https://github.com/<owner>/<other-repo>/pull/<m>
```
