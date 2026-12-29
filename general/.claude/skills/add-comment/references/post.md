# Posting approved drafts (read before any gh/glab write)

Loaded from add-comment SKILL.md step 6. Every gate in SKILL.md still applies: nothing posts without the operator's "post" after seeing the verbatim draft, never in draft-only mode, never to a bot, and the fit check runs before any canned reply.

## Posting steps

6. **Post.** Pick the right endpoint for the platform.

   ### auto-new-day override

   When the session was dispatched by the `auto-new-day` skill (a per-window `gh` write-shim is installed under the sweep's `guards/<TICKET>/bin/gh`), every write call must prepend `AUTO_NEW_DAY_APPROVED=1` to bypass the block. The operator's "post" after seeing the drafts in the pane IS the approval that earns the override (or, in the exit-`3` fallback, their "Post it" on the `AskUserQuestion`) — once you have that go signal, set the env var on the post command (never in draft-only mode). The shim emits a stderr audit line each time the override is used.

   ```bash
   AUTO_NEW_DAY_APPROVED=1 gh api repos/.../comments -X POST ...
   ```

   Outside auto-new-day sessions the env var is a no-op (no shim on `$PATH` is reading it), so this is safe to set unconditionally on every post the skill makes.

   ### GitHub (`gh`)

   **Reply to an existing review comment:**
   ```bash
   AUTO_NEW_DAY_APPROVED=1 gh api repos/OWNER/REPO/pulls/PULL_NUMBER/comments \
     -X POST \
     -f body="<the approved draft>" \
     -F in_reply_to=COMMENT_ID
   ```

   **New line comment on a file:**
   ```bash
   AUTO_NEW_DAY_APPROVED=1 gh api repos/OWNER/REPO/pulls/PULL_NUMBER/comments \
     -X POST \
     -f body="<the approved draft>" \
     -f commit_id=$(gh api repos/OWNER/REPO/pulls/PULL_NUMBER --jq '.head.sha') \
     -f path=PATH_RELATIVE_TO_REPO_ROOT \
     -F line=LINE_NUMBER \
     -f side=RIGHT
   ```
   `side=RIGHT` anchors on the post-change file. Use `LEFT` for the pre-change side (rare).

   **Top-level PR conversation comment:**
   ```bash
   AUTO_NEW_DAY_APPROVED=1 gh api repos/OWNER/REPO/issues/PULL_NUMBER/comments \
     -X POST \
     -f body="<the approved draft>"
   ```

   **Posting as one review** (the draft file's how-to header has a `## post as: review <EVENT>` line, written by a review skill). Submit every surviving `new-line` block as an inline comment of ONE review instead of posting them one by one. `<EVENT>` is `REQUEST_CHANGES` or `COMMENT`. Don't submit a bodiless review first: `gh pr review --request-changes` refuses an empty body, and the inline comments are the review's content. A surviving `top-level` block becomes the review `body`.
   ```bash
   jq -n --arg sha "$(gh api repos/OWNER/REPO/pulls/PULL_NUMBER --jq .head.sha)" --arg event "<EVENT>" \
     --arg b1 "<block 1 body>" --arg b2 "<block 2 body>" \
     '{commit_id:$sha, event:$event, comments:[
        {path:"<path1>", line:<line1>, side:"RIGHT", body:$b1},
        {path:"<path2>", line:<line2>, side:"RIGHT", body:$b2}]}' > /tmp/review.json
   AUTO_NEW_DAY_APPROVED=1 gh api repos/OWNER/REPO/pulls/PULL_NUMBER/reviews -X POST --input /tmp/review.json \
     --jq '.state + " " + .html_url'
   ```
   Report the review URL plus each inline comment URL (`gh api repos/OWNER/REPO/pulls/PULL_NUMBER/reviews/<id>/comments --jq '.[].html_url'`). No header line → post blocks individually as below.

   ### GitLab (`glab`)

   GitLab needs the project ID (numeric or `group%2Fproject` URL-encoded) and the MR IID. Get them from the URL or with `glab mr view --output json`.

   **Reply to an existing discussion (thread a note under it):**
   ```bash
   glab api projects/PROJECT_ID/merge_requests/MR_IID/discussions/DISCUSSION_ID/notes \
     -X POST \
     -F body="<the approved draft>"
   ```
   The `DISCUSSION_ID` is the thread id, not the note id. Find it with `glab api projects/PROJECT_ID/merge_requests/MR_IID/discussions --jq '.[] | {id, notes: [.notes[] | {id, body}]}'`.

   **New line comment on a file:**
   ```bash
   # Grab the diff refs for position
   refs=$(glab api projects/PROJECT_ID/merge_requests/MR_IID --jq '.diff_refs')
   base=$(jq -r '.base_sha'  <<<"$refs")
   head=$(jq -r '.head_sha'  <<<"$refs")
   start=$(jq -r '.start_sha' <<<"$refs")

   glab api projects/PROJECT_ID/merge_requests/MR_IID/discussions \
     -X POST \
     -F body="<the approved draft>" \
     -F position[position_type]=text \
     -F position[base_sha]=$base \
     -F position[head_sha]=$head \
     -F position[start_sha]=$start \
     -F position[new_path]=PATH_RELATIVE_TO_REPO_ROOT \
     -F position[new_line]=LINE_NUMBER
   ```
   For a comment on a removed line, set `position[old_path]` and `position[old_line]` instead.

   **Top-level MR conversation note:**
   ```bash
   glab api projects/PROJECT_ID/merge_requests/MR_IID/notes \
     -X POST \
     -F body="<the approved draft>"
   ```

7. **Record the example.** After every successful post, append a genericized copy of the chosen text to humanize's [`references/examples.md`](../../humanize/references/examples.md) so future runs can see it. The corpus is public: strip names, repos, ticket ids, private links and domain concepts first (rules in humanize's "Voice-training corpus" section). If the script exits `2` it found a private term; genericize and re-run.

   ```bash
   python3 ~/.claude/skills/humanize/scripts/record_example.py \
     --category "<heading>" \
     --body "<exact posted text>"
   ```

   Pick the category that fits — common ones already present:

   - `Replies — agreeing or already done`
   - `Replies — pushback`
   - `Replies — clarifying / asking back`
   - `New line comments — feedback`
   - `New line comments — nit`
   - `Top-level PR/MR comments`

   The script dedups on body text within a category, so re-posting the same line just bumps its `(×N)`. Unknown categories are created at the end of `## Answers`.

   Run this once per posted comment, even if a single skill invocation posted several (e.g. three replies in a loop).

7b. **Project post-post hooks.** If a loaded project rule (a `CLAUDE.md` or a lazy file) says to record posted review comments somewhere, run it now, after each successful post. Best-effort: never block the post on it.

8. **Open in browser (first post of the session only).** If `$BROWSER` is set AND no comment has been opened this session yet, fire-and-forget the posted URL through `$BROWSER` so the user can eyeball formatting. Skip silently when `$BROWSER` is unset.

   Session is tracked with a marker file. Use `$CLAUDE_SESSION_ID` if exposed, fall back to `$TMUX_PANE`, then `$PPID`. Once the marker exists for the session, later posts in the same session do NOT auto-open — they stay quiet so the loop doesn't spam tabs.

   ```bash
   sid="${CLAUDE_SESSION_ID:-${TMUX_PANE:-$PPID}}"
   marker="$HOME/.cache/add-comment/sessions/${sid//[^A-Za-z0-9._-]/_}.opened"
   if [ -n "$BROWSER" ] && [ ! -f "$marker" ]; then
     mkdir -p "$(dirname "$marker")"
     touch "$marker"
     "$BROWSER" "$POSTED_URL" >/dev/null 2>&1 &
   fi
   ```

   `$POSTED_URL` is the `html_url` printed by the `gh`/`glab` post in step 6. Don't block on browser launch — the `&` keeps it async so the skill can finish.

9. **Report the URL(s)** so the user can verify.

## Re-reading the draft file on "post"

5. On "Post", re-read the draft file. Split it on `---` lines into blocks (an empty block between two adjacent `---` counts as "the operator deleted this one"). For each block, apply the body-resolution + skip rules:

   **Body-resolution priority** (which bullet becomes the posted text):
   1. If `- answer:` is present with a non-empty body that isn't `SKIP` → post `- answer:`.
   2. Else if `- shorter_answer:` is present with a non-empty body that isn't `SKIP` and isn't the sentinel `(no shorter version)` → post `- shorter_answer:`. This is the "prefer the shorter one" shortcut — the operator can delete the `- answer:` bullet (or set it to empty/`SKIP`) to opt into the shorter form without hand-copying the body.
   3. Else drop the block.

   **Skip rules** (any one drops the whole block; nothing posts):
   - Block is empty (no bullets between the surrounding `---` lines).
   - BOTH `- answer:` AND `- shorter_answer:` are missing/empty/`SKIP`/`(no shorter version)`. (If only one is present and valid, it wins per the priority above.)

   For every block that survives, determine the post kind from the bullets present (see step 2's "Kind detection" rule): `- thread_id:` → reply; else `- file:` → new-line; else → top-level. Then POST via the matching endpoint from step 6. Record each posted body to humanize's `references/examples.md` as usual (record the resolved body — the one that actually posted, not both).

   The draft file is the source of truth. There is no sidecar to fall back to; deleting a block IS the gesture for "don't post this one," deleting only `- answer:` IS the gesture for "post the shorter one," and the parser respects both without further prompting.

6. After the loop, clean up the draft file (`rm -f /tmp/add-comment-drafts-<REPO>-<PR>-<TS>.md`).
