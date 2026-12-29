# Draft file and qa pane format

Loaded from add-comment SKILL.md step 5. Covers building the single draft file, its header, the block shapes, bullet semantics, and opening the pane. Posting the surviving blocks is in `post.md`.

### How the draft file + pane work

The qa helper opens the draft file described below in a sibling tmux **pane** (or a `$TERMINAL` window without tmux), for any number of blocks including one. Never swap in an `AskUserQuestion` picker while a pane/terminal can be opened, and never open the draft in a new tmux window.

**Single draft file, one block per finding.** Every reply or new comment the skill is asked to draft in one invocation goes into ONE draft file with a `# block N` per finding. Never write one draft file per finding, and never open the draft in a separate tmux window. The operator wants to see every candidate reply on one screen so they can scan, edit, or `SKIP` each in the same editor buffer without switching windows. When a caller (`pr-code-review` post-loop, `pr-comment-fix` batch, or the operator asking to answer several threads at once) hands the skill multiple targets, the skill batches them into a single draft; if the caller hands them in one at a time, the skill still reserves the file and appends new blocks to it on the next invocation within the same session (see step 3 for the append-vs-new-file rule).

1. Build ONE file under `/tmp/`:
   - `/tmp/add-comment-drafts-<REPO>-<PR_OR_MR>-<TIMESTAMP>.md` (`<REPO>` is the bare repo name, e.g. `widget-api`, so drafts for two PRs are told apart by filename) — human-editable, one block per reply. All post metadata (target file/line, thread id) lives in the draft's bullets. No sidecar JSON. The `.md` extension is deliberate: `---` separators render as horizontal rules and the bullet fields render as a list, giving free syntax highlighting.

2. **File header (single occurrence, once per file, ABOVE the first `---`).** Two h1 sections in this order: the how-to block (h1 + h2 instructions), then a `# Comments` h1 that carries the metadata lines AND every `---`-delimited comment block below. Both live above / around the blocks and are not repeated per-block:

   ```
   # how to use this file

   ## each `---`-delimited block is one PR comment to post
   ## edit `- answer:` to change the body
   ## delete `- answer:` (or set it to empty or `SKIP`) to post `- shorter_answer:` instead
## set both to `SKIP`, or delete the whole block, to drop it
      ## `- context:` is display-only
   ## `- comment:` (only in reply blocks) is what the reviewer said, display-only
   ## `- answer:` is ALWAYS the last item in a block
   ## when done, tell me "post" (in the claude pane) — i re-read this file, post the survivors, then clean up

   # Comments

   title: <PR / MR title verbatim>
   author: <PR-or-MR author's login>
   pr: <full URL to the PR / MR>

   ---

   <block 1 bullets>

   ---

   <block 2 bullets>

   ---
   ```

   Rules:
   - `# how to use this file` is the first h1. Do NOT stuff a PR-flavored h1 up here (`# PR #14 draft replies — ...` is the wrong shape); the how-to gets the h1 slot.
   - Each instruction below the h1 is its own h2 (`## <instruction>`). One h2 per instruction. Do NOT collapse them into bullets under a single h2 heading, and do NOT keep them as plain-text comment lines (`# - ...`).
   - A review skill may add `## post as: review <REQUEST_CHANGES|COMMENT>`. Its presence makes the post phase submit all blocks as one review (`post.md`, "Posting as one review"); the operator can edit the event or delete the line.
   - `# Comments` is the second h1. Everything from `# Comments` down to the end of the file lives inside this section: the three metadata lines AND every `---`-delimited block.
   - Under `# Comments` (with a blank line above), three plain-text metadata lines in this exact order: `title:`, `author:`, `pr:`. No `#` prefix — they're not headings.
   - `title:` is the PR / MR title verbatim (from `gh pr view <N> --json title --jq .title` or `glab mr view --output json | jq -r .title`). If it already starts with a ticket id or prefix, leave it as-is.
   - `author:` is the PR/MR author's GitHub / GitLab login (`gh pr view <N> --json author --jq .author.login` / `glab mr view --output json | jq -r .author.username`). It appears ONCE at the top; do NOT repeat it per-block.
   - `pr:` is the full URL to the PR / MR.
   - The parser reads all three for display; none of them affect posting.

3. Block shape in the draft file. Blocks are separated by `---` on its own line, with **one blank line above AND one blank line below every `---` separator** — no headings, no anchor HTML comments. Each block is a small set of bullet lines. Which bullets are present determines what the parser does with the block. **Bullet order matters: `- answer:` is ALWAYS the last bullet in every block.**

**The blank-line rule around every `---` is mandatory.** It gives every block a visual gap in the editor, keeps horizontal-rule rendering clean in markdown viewers, and stays scannable in nvim / less. When parsing, whitespace-only lines directly adjacent to any `---` are treated as part of the separator and stripped before block-content evaluation. A block whose content (after stripping) contains no `- ` bullets counts as deleted / empty (see step 5 skip rules).

   **New line comment** (about a specific file/line):
   ```
   ---

   - file: <path>:<line>
   - kind: new-line (<SEVERITY> <EVIDENCE>)
   - context: <what we did / decided / verified — display only>

   - shorter_answer: |
       <same point, cut roughly in half, wrapped at 50 cols>

   - answer: |
       <the proposed comment body, wrapped at 50 cols if it exceeds one line>

   ---
   ```

   **Reply to an existing thread** (`- thread_id:` present, `- file:` absent):
   ```
   ---

   - thread_id: <comment id or discussion id>
   - kind: reply
   - reviewer: <original commenter's login — who we're replying to>
   - posted: <YYYY-MM-DD of the comment being replied to, plus " (today)" when it matches the current date — display only>
   - comment: <what the reviewer raised — display only, verbatim or paraphrased>
   - context: <what we did about it — display only>

   - shorter_answer: |
       <same reply, cut roughly in half>

   - answer: |
       <the reply body>

   ---
   ```

   **Top-level PR/MR comment** (neither `- file:` nor `- thread_id:`):
   ```
   ---

   - kind: top-level
   - context: <what this comment addresses — display only>

   - shorter_answer: |
       <same point, cut roughly in half>

   - answer: |
       <the comment body>

   ---
   ```

   Bullet semantics:
   - `- file:` → presence signals "new line comment". Accept `path:line` or two separate bullets `- path:` + `- line:`. The commit id is resolved at post time from the PR head SHA (`gh api repos/<owner>/<repo>/pulls/<N> --jq .head.sha`), so no `- commit:` bullet is needed.
   - `- side:` → `RIGHT` (post-change) or `LEFT` (pre-change). Optional; defaults to `RIGHT`.
   - `- thread_id:` → presence signals "reply to existing thread".
   - `- reviewer:` → **only present on reply blocks.** Display-only. The login of whoever left the original comment (`.user.login` on GitHub, `.author.username` on GitLab) — lets the operator tell who they're answering without cross-referencing the thread id. Omit on new-line and top-level blocks (there's no prior commenter to name).
   - `- posted:` → **only present on reply blocks.** Display-only, parser ignores it. The `YYYY-MM-DD` the replied-to comment was posted, with ` (today)` appended when it matches the current date, so the operator can tell a fresh thread from an old one at a glance. Use the reviewer's most recent comment in the thread for a re-upped thread. Omit on new-line and top-level blocks.
   - `- kind:` → display-only, one of `new-line`, `reply`, `top-level`, optionally followed by a parenthesized severity/evidence tag for review batches (`new-line (BLOCKER traced)`). The parser derives the actual kind from the presence rules below, not from this bullet.
   - `- comment:` → **only present on reply blocks.** Display-only. On new-line and top-level blocks, do NOT include a `- comment:` bullet — the new comment IS the reply, there's no reviewer statement to quote.
   - `- answer:` → the body that will actually be posted. **ALWAYS the last bullet in the block.** Editable. Set to `SKIP` (case-insensitive), leave empty, or delete the whole block to drop it.
   - `- shorter_answer:` → the SHORTEST postable form of `- answer:`: the ONE core point, ideally a single line. **Default to just the position / the observation itself, then STOP.** The reason, the mechanism, and the ask are ALL cuttable, drop them unless removing them makes the point unclear or wrong. Worked example: for the full answer "`*assignedUser.LastUpdated` is deref'd here with no nil check, same at :509. it's `*time.Time`/`omitempty` and zap evals eagerly so `Debug` doesn't dodge it, panics after the grant already succeeded if the vendor omits it. guard it or use `zap.Any`", the shorter_answer is just "`*assignedUser.LastUpdated` is deref'd with no nil check (same at :509)." Keep ONLY: (1) the position, hedged to match how you verified it (never upgrade an inference to a verdict, see "Match the claim's strength" above), and (2) a doc/spec URL on its own trailing line (URLs are free, never counted against length). The URL is PREFERRED, not just tolerated: short + a doc link is the ideal shape, so keep the one from `- answer:` and add one when the point has a public source the answer didn't link (as long as it genuinely backs the claim). The best shorter_answer is one line plus a link. Everything else goes: the reason, the mechanism, restated symbol names, magnitude/severity, the "not blocking since..." aside, the "or better..." fork, the confessional tail, and usually the ask too (a bare observation on the anchor line stands on its own, the author can see the code). Target ONE sentence; a second only when the point is genuinely wrong without it. Plain words, full nouns not slang. **It posts when the operator deletes `- answer:`** (or sets it to empty or `SKIP`), per `post.md` body-resolution priority, so it must be genuinely postable, not a teaser.
     - **Links (URLs) are free and stay** on their own trailing line (own paragraph, blank line above), verbatim, not counted against the length.
     - **Links (URLs) are always allowed and do not count against the length.** Keep the spec URL from the answer, on its own line at the end, exactly as-is. Don't strip URLs to save characters.
     - Keep the same nouns spelled out ("capabilities" not "caps", "documentation" not "docs"); do NOT trade brevity for slang or abbreviations.
     - If genuinely no shorter version is possible without losing the meaning, write `- shorter_answer: (no shorter version)` and leave `- answer:` as the only draft.
     - **Length self-check (required, before the block goes in the file): a `- shorter_answer:` that is not visibly shorter than its `- answer:` is a bug, not a shorter version.** After drafting it, eyeball the two: the shorter should be at most ~half the answer's words (URLs and any quoted `>` line don't count). If it's within a clause or two of the answer, it failed, cut it to the bare position/observation, or write `(no shorter version)` if the answer is already one short line. Two near-identical lengths defeat the entire point of offering both, so never surface that.
     - More full → shorter pairs (the shorter is the whole comment, not a teaser):
       - full: "this classifies every 429 as `codes.Unavailable`, but role.go and resource_sets_bindings.go still wrap the raw error with `%s`, so a 429 on those grant paths stays `codes.Unknown` and the retryer skips it." → shorter: "role.go and resource_sets_bindings.go still bypass the classifier, so 429s there stay `codes.Unknown`."
       - full (cites a doc): "i can't find a `DELETE /users/{id}` in the ramp openapi, only `POST /users/{id}/deactivate`, so i don't think hard delete is supported here. https://docs.ramp.com/..." → shorter: "no `DELETE /users/{id}` in the ramp openapi, only deactivate, is hard delete actually supported?\n\nhttps://docs.ramp.com/..." (URL stays, on its own line)
       - full (hedged inference): "not sure this dedupes when the same user is in two groups, looks like each group membership emits its own grant and there's no set on the id." → shorter: "not sure this dedupes when a user is in two groups." (hedge survives the cut)
       - full: "worth a one-line comment above this saying semantic-patch returns 200 on partial failure, easy to lose track of otherwise." → shorter: "worth a comment that semantic-patch returns 200 on partial failure."
   - `- context:` → display-only, for the OPERATOR, never posted. It must NOT restate the `- answer:` / `- shorter_answer:` (they're right there); it adds the bit the operator needs to trust or act on the finding that the comment itself doesn't carry: the concrete thing observed, the severity, the evidence, a pointer. As short as possible, 1-2 lines, a short example if it helps understanding ("e.g. user-0001 keeps only its group membership"). If the answer already says everything, write `- context: (nothing to add)` rather than padding. It CAN name internal/local detail (mock, live run, ticket) since it never ships. Can be multiline (same block-scalar shape as answers below).

   **Multiline bullets (`- answer:`, `- shorter_answer:`, `- context:`).** When the body exceeds ~75 characters, format it as a YAML-style block scalar with the `|` marker, indented, wrapped at a **75-character column limit**:

   ```
   - context: |
       first line wraps at 75 chars max
       second line wraps at 75 chars max

   - shorter_answer: |
       first line wraps at 75 chars max
       second line wraps at 75 chars max

   - answer: |
       first line wraps at 75 chars max
       second line wraps at 75 chars max
   ```

   When the body fits in ≤ 75 chars, keep it inline: `- answer: done.` — same rule for `- context:` and `- shorter_answer:`.

   **Blank line before each EDITABLE bullet (`- shorter_answer:`, `- answer:`).** The operator only ever edits or deletes these two, so put a blank line above each so it's a clean paragraph to drop (`dap` in vim) or rewrite. The display-only bullets the operator won't touch (`- file:`, `- kind:`, `- comment:`, `- context:`) pack together with NO blank lines between them, a single grouped header at the top of the block. So a block reads: the display-only group, blank line, `- shorter_answer:`, blank line, `- answer:`. When parsing, a blank line BETWEEN two `-` bullets is structural whitespace (not part of any bullet's value); only blank lines INSIDE a `|` block scalar are preserved as paragraph breaks in that bullet's body.

   The 75-char wrap is the standard soft column limit; it keeps the draft file scannable in any tmux pane and matches the typical editor gutter. The parser strips the `|` marker and joins lines with single spaces (preserving intentional blank lines inside the body as paragraph breaks; blank lines BETWEEN bullets are structural whitespace and not part of any bullet's value). Spec URLs at the end of an answer body should sit on their own line to avoid being wrapped mid-URL — URL length does not count against the 75-char limit.

   Kind detection is by bullets present, in this order: `- thread_id:` → reply; else `- file:` → new-line; else → top-level. Two of them present at once is an error; the parser aborts and asks the operator to fix.

   Block index is positional (order of `---`-separated chunks in the file). Since there is no sidecar, deleting a whole block simply removes that entry from the batch. Rearranging blocks is fine (each is self-describing).

3. Open the draft file by delegating the pane/terminal plumbing to the **qa** skill's helper, which owns the split-direction and pane-reuse logic:

   ```bash
   ~/.claude/skills/qa/scripts/open-qa-pane.sh /tmp/add-comment-drafts-<REPO>-<PR>-<TS>.md
   ```

   The helper splits a sibling pane off Claude's pane (right at 70% width, or below at 60% height when a neighbour already sits to the right), reuses the pane on a repeat call for the same file, and never opens a new window. When `$TMUX` is unset it opens the draft in a fresh `$TERMINAL` window instead, so the operator can still edit (see the fallback note below). This skill keeps ownership of the draft file's format (the block shape above); qa only opens and re-reads it.

   Rules:
   - **Never open the draft in a new tmux window.** The operator will not switch windows to review a batch of drafts. The pane keeps everything on one screen. (The qa helper enforces this: it only ever splits a pane.)
   - **Append, don't spawn a new draft file, on a same-session second invocation.** If a draft file from THIS session already exists (grep `/tmp/add-comment-drafts-<REPO>-<PR>-*` and pick the newest whose timestamp is within the last hour), append the new blocks to that file and re-run the helper on the same path — it focuses the already-open pane rather than opening a second one. The operator ends up with a single draft file that grows as findings arrive.
   - **Revise against the current file, never an earlier copy.** When the operator asks for changes to an open draft, re-read it first and make targeted edits on top of their edits. See the qa skill's "every update to an open qa file starts from its CURRENT on-disk state" rule.

4. Surface a one-line "edit `- answer:`, `SKIP` the ones you don't want, then say 'post'" message in chat and STOP. Do NOT call `AskUserQuestion` — the pane IS the confirmation surface, and the operator's "post" is the go signal. (`AskUserQuestion` only appears when the helper exited `3`, i.e. no tmux and no `$TERMINAL`; see step 5 in the Workflow.) When the operator says "post", re-read the file and post every surviving block (bot threads never get a block, see "never reply to bot comments").

A worked example of the file shape:

```
# how to use this file

## each `---`-delimited block is one PR comment to post
## edit `- answer:` to change the body
## delete `- answer:` (or set it to empty or `SKIP`) to post `- shorter_answer:` instead
## set both to `SKIP`, or delete the whole block, to drop it
## `- context:` is display-only
## `- comment:` (only in reply blocks) is what the reviewer said, display-only
## `- answer:` is ALWAYS the last item in a block
## when done, tell me "post" — i re-read this file, post the survivors, then clean up

# Comments

title: [ABC-1234] Fix partial-failure guard on grant
author: alice-dev
pr: https://github.com/example-org/widget-api/pull/12

---

- thread_id: 3494400256
- kind: reply
- reviewer: bob-dev
- posted: 2026-03-12
- comment: grant returns 200 even on partial failure, add a guard on errors == []
- context: addressed by 695d6a8. pkg/config/config.yaml:418 now requires members non-empty AND errors empty.

- shorter_answer: (no shorter version)

- answer: done.

---

- thread_id: 3494400267
- kind: reply
- reviewer: bob-dev
- posted: 2026-03-14 (today)
- comment: deleting the last Owner returns 400, map it
- context: openapi documents only 204/401/403/404/409/429 for DELETE /members/{id}. live curl returned 409. kept 409, tightened the message.

- shorter_answer: openapi has no 400 here. kept 409 with a wider message.

- answer: |
    no 400 in the openapi. kept 409, expanded the message to cover self / last owner /
    scim.

---

- file: pkg/config/config.yaml:418
- kind: new-line
- context: linked to the customer-outage postmortem in #ops

- shorter_answer: |
    worth a one-line comment here. semantic-patch returns 200 on partial failure, easy
    to lose track of.

- answer: |
    worth a one-line comment above this saying "reject when errors is non-empty,
    semantic-patch returns 200 on partial failure". easy to lose track of
    otherwise.

---
```

Things to notice:
1. `# author:` and `# pr:` appear ONCE in the header, not per-block. Author is the PR/MR author's login.
2. There is no `- commit:` bullet on new-line blocks — the parser resolves the head SHA from the PR at post time.
3. The `- comment:` bullet only appears on **reply** blocks (what the reviewer said). New-line and top-level blocks omit it.
4. The `- reviewer:` bullet only appears on **reply** blocks too — it's the login of the person who left the original comment, so the operator knows who they're answering without looking up the thread id. New-line and top-level blocks have no prior commenter, so they omit it.
5. The `- posted:` bullet (reply blocks only) is the date the replied-to comment landed, `YYYY-MM-DD`, with ` (today)` appended when it's the current date, so the operator can spot a fresh thread versus an old one at a glance.
5. `- answer:` is always the LAST bullet in every block.
6. Answers longer than ~50 chars use the YAML `|` block-scalar form, indented, wrapped at a 50-char column limit. Short answers stay inline (`- answer: done.`).
7. `shorter_answer` stays in the same voice (lowercase, plain words, contractions), just tighter. Keep full nouns. "capabilities" not "caps", "documentation" not "docs", "openapi" is fine because it's the schema-file name the reader will recognize.

Everything the parser needs is in the file header + each block's bullets. Rearranging blocks is fine (each block is self-describing). If a block is missing required bullets for its kind (e.g. `- file:` present but no `- answer:` at all), the parser aborts on that block with a clear error and skips it — other blocks still post.
