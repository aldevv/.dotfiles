# Closing block: what it looks like

The last thing a finished run prints. Top: what happened. Bottom: what you do now, then the merge
state, then the link to each PR as the very last lines. `<...>` is a placeholder. Sections with nothing in them are left out.

## Own-work (your branch or PR; also status and follow-up windows)


---

**&lt;repo&gt;#&lt;n&gt;** · 2 local commits on &lt;branch&gt;

- Checks: mock e2e (evidence/01-mock-sync.log; &lt;why not live&gt;) · push checklist: 5 of 6 passed, failed: &lt;item&gt;
- Files: ~/reports/&lt;date&gt;/inreview/&lt;TICKET&gt;-&lt;slug&gt;/ · saved 1 rule to &lt;lazy file&gt;

### Changes
- &lt;what changed&gt;, so &lt;why&gt; (`<file>:<line>`)
- &lt;what changed&gt;, so &lt;why&gt; (`<file>:<line>`)

### Feedback: 1 fixed, 1 reply drafted, 1 open
| # | Sev      | Status        | Evidence   | Who     |
|---|----------|---------------|------------|---------|
| 1 | -        | fixed today   | reproduced | &lt;login&gt; |
| 2 | 🟡 minor | reply drafted | cited      | &lt;login&gt; |
| 3 | 🟠 major | open          | traced     | &lt;bot&gt;   |

1. `<file>:<line>` "&lt;quote, cut with …&gt;" → &lt;what changed&gt;. checked: evidence/02-unit-tests.log
2. `<file>:<line>` "&lt;quote&gt;" → reply: &lt;gist&gt;. checked: [docs](&lt;url&gt;)
3. `<file>:<line>` "&lt;quote&gt;" → not fixed: &lt;why&gt;, see Calls I made. checked: `<file>:<line>`

### Calls I made
- &lt;call&gt; over &lt;other option&gt;: &lt;why, source&gt; (asked by &lt;login&gt;)

### Your move
1. **Push: `git push origin HEAD:<branch>`**
2. Post the reply to &lt;login&gt;: ~/&lt;path&gt;/&lt;drafts&gt;.md
3. Decide &lt;gist of the call&gt; (went with &lt;answer&gt;)
4. (optional) &lt;short item, exact target&gt;

Merge: ⛔ blocked, 2 unpushed commits, no approval · approved: no (waiting on &lt;login&gt;) · 1 open thread, 0 blockers, 0 high, 0 medium, 1 low (resolving not required)

- PR: https://github.com/&lt;owner&gt;/&lt;repo&gt;/pull/&lt;n&gt;

---


## Review (a teammate's PR; comments drafted, never posted)


---

**⛔ Request changes** · &lt;repo&gt;#&lt;n&gt; · re-review of &lt;a&gt;..&lt;b&gt; only (3 commits)

- Checks: ran &lt;tests&gt; (evidence/01-tests.log) · only read &lt;what&gt;
- Files: ~/reports/&lt;date&gt;/inreview-others/review-&lt;repo&gt;-&lt;n&gt;/ · drafts: 1 in ~/&lt;path&gt;/&lt;drafts&gt;.md, 0 posted

### Findings: 1 major, 1 minor
| # | Sev      | Status | Evidence | Where         |
|---|----------|--------|----------|---------------|
| 1 | 🟠 major | new    | traced   | `<file>:<ln>` |
| 2 | 🟡 minor | on PR  | inferred | `<file>:<ln>` |

1. &lt;one-phrase defect&gt; ([docs](&lt;url&gt;)). checked: `<file>:<ln>` → `<file>:<ln>`. Not reproduced: &lt;why&gt;
2. &lt;one-phrase defect&gt;, raised by &lt;login&gt;. checked: diff only

### Prior items: 2 fixed, 0 open
| # | Sev      | Status | Evidence | Who            |
|---|----------|--------|----------|----------------|
| 3 | 🟠 major | fixed  | traced   | me, not posted |
| 4 | -        | fixed  | cited    | &lt;login&gt;        |

3. "&lt;my prior finding&gt;" → &lt;what the new commits changed&gt;
4. "&lt;their comment&gt;" → &lt;what changed&gt;

### Your move
1. **Post the new major, &lt;gist&gt;: ~/&lt;path&gt;/&lt;drafts&gt;.md**
2. (optional) Run build and tests before approving: `<command>`

Merge: ✅ ready · approved: no (waiting on &lt;login&gt;)

- PR: https://github.com/&lt;owner&gt;/&lt;repo&gt;/pull/&lt;n&gt;

---


The review's own opinion lives in the verdict line and item 1. `Merge:` is the live GitHub state
from `merge-state.sh`, so it can read `ready` while you still request changes.

## Short cases (nothing to report)

Approve:

---

**✅ Approve** · &lt;repo&gt;#&lt;n&gt; · &lt;N&gt; files, no blocker or major

- Checks: ran &lt;tests&gt; (evidence/01-tests.log) · only read &lt;what&gt;
- Files: ~/reports/&lt;date&gt;/inreview-others/review-&lt;repo&gt;-&lt;n&gt;/

### Findings: none

### Your move
1. **Approve: `gh pr review <n> --approve`**

Merge: ⛔ blocked, no approval · approved: no (waiting on &lt;you&gt;, &lt;login&gt;)

- PR: https://github.com/&lt;owner&gt;/&lt;repo&gt;/pull/&lt;n&gt;

---


Nothing owed, two PRs:

---

**&lt;repo&gt;#&lt;n&gt;** · pushed, no code changes this run

- Checks: none (nothing new to test)
- Files: ~/reports/&lt;date&gt;/inreview/&lt;TICKET&gt;-&lt;slug&gt;/

### Your move
1. **Nothing, waiting on &lt;login&gt;'s review**

Merge &lt;repo&gt;#&lt;n&gt;: ⛔ blocked, no approval · approved: no (waiting on &lt;login&gt;)

Merge &lt;other-repo&gt;#&lt;m&gt;: ✅ ready · approved: yes (&lt;login&gt;)

- PR: https://github.com/&lt;owner&gt;/&lt;repo&gt;/pull/&lt;n&gt;
- PR: https://github.com/&lt;owner&gt;/&lt;other-repo&gt;/pull/&lt;m&gt;

---

