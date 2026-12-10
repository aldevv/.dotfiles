---
name: add-comment
description: Draft a short, casual review comment on a GitHub PR or GitLab MR, a reply or a new line comment, confirm with the user, optionally fact-check with subagents, then post via gh or glab. Triggers on "/add-comment", "/pr-comment", "/pr-comment-answer", "/mr-comment", "answer this PR/MR comment", "answer the comment", "respond to this comment", "reply to this review comment", "draft a reply", "draft the reply", "draft a response", "draft the response", "draft a reply to <reviewer>", "draft a response to <reviewer>", "answer all of <reviewer>'s comments", "respond to all open threads", "mark all as done/fixed", "post a comment on PR #N", "post a comment on MR !N", "leave a comment on this line", "open the comment pane", "open the comment window", "open the draft pane", "open the draft window", "open the draft file", "open the answer draft pane", "open the answer draft window", "open the drafts", "open the drafts pane", "open the drafts window", "open the answer pane", "open the answer window", "show me the draft comments", "show the draft comments", "show me the draft pane", "show the draft file", "surface the drafts", "put the drafts in a pane", "put the drafts in a window", or when the user wants to draft, answer, or batch-acknowledge review comments on a PR or MR. Fires even when the trigger phrase is bundled with other actions (e.g. "draft the reply to X and post it"). Any phrasing that asks for a drafts pane / drafts window / drafts file for PR or MR review comments loads this skill.
---

# add-comment

Draft a short, human review comment on a GitHub PR or GitLab MR, surface it in an editable qa pane for the operator to edit/approve (mandatory, not an `AskUserQuestion` picker), optionally fact-check with subagents, then post.

## Routing (decide before drafting)

Three flavors. Pick exactly one:

1. **Reply to an existing comment** — the user is answering a thread (gave a comment URL, said "reply to <reviewer>", "answer this comment"). Post as a note under the existing discussion. Don't relocate the reply to a different line, even if a different line would anchor better.

   **CRITICAL: answering a comment MUST be a threaded reply.** When the intent is to respond to something a reviewer said, post it in-reply (GitHub `in_reply_to`, GitLab `discussions/<id>/notes`), never as a fresh top-level or new-line comment that floats free of the thread. If a threaded reply is genuinely impossible (no reply endpoint for that comment type, or you only have the comment text and no id / discussion id), quote the original comment at the top of the body (`> <what they said>`) so it's unambiguous which comment you're answering. A standalone answer with no reply link and no quote is wrong: the reader can't tell what it responds to.
2. **New line comment** — a NEW comment AND the feedback is about a specific file/line of code. This is the default for any new comment that critiques, questions, or suggests a change to code. Anchor it on the exact line the comment is about. If you don't know the line yet, find it before posting (read the diff or the file).

   **CRITICAL: the anchor line MUST match the comment's subject.** Before finalizing an anchor, read the target line and confirm the code AT that line is what the comment describes. Common mis-anchor patterns to avoid:
   - Anchoring on the FIRST line in a block of related lines when the comment is about the LAST one (or vice versa). Pick the line whose code the reader will look at to understand the comment.
   - Anchoring on a nearby line (e.g. a validation guard) when the comment is actually about a different construct (e.g. the vendor call several lines later). If the comment says "wrap gocloak errors" and mentions `MapAPIError`, the anchor must be the line where the gocloak call happens (e.g. `o.client.CreateUser(...)`), NOT the line where the earlier `nil` guard runs. Reader lands on the anchor first; that line must ground the comment.
   - Anchoring on a `+` line that happens to be nearby but doesn't itself demonstrate the issue. When the comment references multiple sites (":127, :134, :139"), pick the line where the underlying pattern is clearest, not the numerically-first one.
   - When drafting from a review report that cites multiple line numbers, re-read each cited line and pick the primary anchor deliberately. Don't default to the first number in the list.

   Concrete check before posting: read the anchor line's code, restate what it does in one sentence, then re-read the comment body. If the sentence and the body don't naturally connect ("this line does X. the comment says Y about X"), the anchor is wrong; find the right line and rewrite the block.
3. **Top-level MR/PR comment** — a NEW comment AND there is no specific line of code to anchor on (general questions about the MR, scope/approach feedback that spans the whole change). Only use this when no line could carry the same comment.

Hard rule: if the draft references a file, function, variable, or specific code behaviour, it MUST be a line comment, not a top-level comment. Top-level is the fallback only when the comment is genuinely MR-wide.

## CRITICAL: draft-only mode (never posts)

On when the caller's args say `draft-only`, OR `$AUTO_NEW_DAY_DATE_DIR` is set (an unattended auto-new-day run) and the operator has not said "post" in this conversation. In this mode:

- Nothing posts, ever: no `gh`/`glab` write, no reaction, no thread resolve.
- The all-"done." shortcut (step 3) and the direct-dictation shortcut don't apply: every batch goes to the draft file and the qa pane.
- `AUTO_NEW_DAY_APPROVED=1` is never set.
- After the pane opens (step 5), return control to the caller with the draft file path instead of STOP, so the caller finishes its own closing steps.

The operator's later "post" in the conversation ends draft-only mode for that batch.

The short step list for this mode is [`references/draft-only.md`](references/draft-only.md); the interactive Workflow below applies only where that file says so.

## CRITICAL: no re-review pings or change recaps

Never draft a top-level comment that pings reviewers for another look or recaps what changed since the last round ("everything from the last round is in at <sha>...", "@a @b could you take another look"). The operator does not want them: reviewers see new commits themselves, and the recap wastes the operator's time to read and trim. This holds even when a caller (a dispatch seed, another skill) asks for "the comment that moves the PR forward": draft thread replies that need a real answer, or nothing. Only write one when the operator asks for that specific comment in this turn.

## CRITICAL: never reply to bot comments

Never draft or post a reply to a comment authored by a bot (login ends in `[bot]`, or is `github-actions`, `coderabbitai`, etc.). Bots don't read replies. Fix the code or leave the thread alone; if the bot's point was declined, say so to the operator in chat, not on the PR. Drop bot targets before writing the draft file.

## CRITICAL: "+1 <thread/comment>" = a reaction, never a comment

When the operator says "+1 <X>" / "thumbs up <X>" / "upvote <X>", add an emoji reaction to that comment and post NO text. Skip drafting, `humanize`, the qa pane, and `record_example.py`; the instruction is the approval. Prefer an "x2"/"me too" emoji if the platform has one, else thumbs up.

- GitHub has no x2 reaction (only `+1 -1 laugh confused heart hooray rocket eyes`), so use `+1`. Review-thread comment: `AUTO_NEW_DAY_APPROVED=1 gh api repos/OWNER/REPO/pulls/comments/COMMENT_ID/reactions -X POST -f content='+1'`. Conversation comment: `.../issues/comments/COMMENT_ID/reactions`.
- GitLab: award emoji on the note, `glab api projects/PROJECT_ID/merge_requests/MR_IID/notes/NOTE_ID/award_emoji -X POST -f name=thumbsup` (no x2 there either).
- For a thread, react to the root comment (the reviewer's point), not the latest reply.

## Direct-dictation shortcut: `post <exact text>`

When the operator's instruction already names the literal reply body (`post "done"`, `just say "done"`, `reply with "lgtm"`), that dictation is both the draft and the approval at once. Skip drafting, `humanize`, fact-check, and the qa pane, post the exact text (unmodified, no elaboration, no added context) to the target thread/line right away.

Applies ONLY when the operator names the exact string to post. Open-ended asks ("reply confirming we fixed it", "answer them") still go through the full draft-and-pane workflow, they haven't dictated the words.

Still record the posted body via `record_example.py` (step 7) and still resolve the thread per the caller's own rule. Only the draft/pane steps are skipped.

## Fit check before a canned confirmation posts

A blanket confirmation (`done`, `fixed`, `lgtm`, `good catch`) is only truthful on a thread that asked for a change you actually made in full. Before posting ANY canned body, check each target thread and HOLD the ones where it would be wrong or misleading:

- The thread is a **question**, not a change request (`why not X?`, `is this intended?`, `where does Y come from?`, `have you considered Z?`). "done" answers nothing, it needs a real reply.
- The fix only **partially** matches the ask, or you solved it a different way / declined half of it. "done" overclaims what landed.
- **Nothing changed** for that thread (you decided it needs no change, or the point was disproved). "done" implies a change that isn't there.

Handling, in this order:

1. **Post every OTHER pending reply that DOES fit right away** (the clean `done`/`fixed`/real answers). Do not block the whole batch on one bad-fit thread.
2. **Then STOP and surface each HELD thread to the operator**, one per held thread: the comment URL, the reviewer's verbatim text (quote it in chat), and one line on why the canned body does not fit ("this is a question", "fix was partial: X landed, Y didn't", "declined, so nothing to confirm").
3. Wait for the operator to dictate the real reply (a genuine answer, or the partial-fix explanation) or say to drop it. Never substitute the canned body for a real answer, and never silently skip the thread.

This OVERRIDES the direct-dictation shortcut above and the trivial-"done" batch shortcut in step 3: even when the operator said `post "done"` across a batch, a target that fails the fit check is held and surfaced, not posted. "post done to the ones it applies to" is the operator trusting you to make exactly this call.

## Tool

Pick from the URL: `github.com` → `gh`, `gitlab.*` → `glab`. PR `#N` is gh; MR `!N` or any gitlab.* URL is glab. Ask if unclear.

## Voice (non-negotiable)

Read like a tired engineer on Slack, not a memo. Base voice (brevity, plain words, simple grammar, lowercase, no greetings, no em dashes, no formal hedges, contractions, no AI-slop vocab, no unusual noun shortenings) lives in the **`humanize`** skill, every draft runs through it (Workflow step 3). What's below is specific to PR/MR review comments, on top of that base:

- **No bullets, no headings, no code blocks** unless you really need to quote a snippet.
- **Position first.** Then the reason. Then maybe one clarification. Stop.
- **Backticks for every code identifier.** Function names, type names, package names, method names, variable names, error codes, gRPC codes, HTTP status codes, JSON field names, config keys, CLI flags, file paths — wrap in backticks. GitHub / GitLab render backtick spans as monospace, which visually separates code from prose and makes the comment easier to scan. Concrete: write `` `MapAPIError` `` not `MapAPIError`, `` `IsAlreadyExistsError` `` not `IsAlreadyExistsError`, `` `codes.Unknown` `` not `codes.Unknown`, `` `*gocloak.APIError` `` not `*gocloak.APIError`, `` `pkg/config/config.yaml:418` `` not `pkg/config/config.yaml:418`. Exceptions: don't backtick prose that names a concept generically ("the users endpoint", "the auth flow", "the pagination cursor"); backticks are for THIS SPECIFIC identifier the reader can grep for. Regular English words never get backticks.
- **Name the library for symbols the author doesn't own.** When the comment references a function, type, or field that lives in a dependency, an sdk, or vendored code (not the author's diff), say where it lives — "`getCredentialDetails` in `some-sdk`", "the sdk's `accountManagers` map", "`gocloak.APIError` from the gocloak client". Otherwise the author goes looking for it in their own code and can't find it. Symbols the author defined in this repo need no qualifier.

Also fine either way: established code-identifier shortenings that appear as-is in the codebase (`ctx`, `req`, `resp`, `err`, `ok`, package names). The reader sees them in the diff, no translation needed.

- **No internal-tooling refs in the answer body.** Never mention `claude.md`, `CLAUDE.md`, `work claude.md`, `~/.claude`, `.claude/lazy`, the review skill by name, or any other internal-tooling artifact. The PR author doesn't know or care about our review pipeline — those refs leak our process into their diff. If the position is grounded in a rule, state the rule in plain terms and (see next bullet) link the public source. Applies to `- answer:` and `- shorter_answer:` bodies. `- context:` is display-only and can mention internal artifacts freely.
- **No local verification-setup refs in the answer body either.** How WE checked the finding is not the author's business: never describe your local repro, e.g. "against the mock", "the mock/stub server", "the test fixture i set up", "our test rig", "when i ran it locally", "over N runs", or a generated output file you inspected. Those describe our setup, not their code, and they weaken the comment by grounding it in a private harness instead of the actual behavior. State what is true about the code and the public docs/spec, and phrase the check as a question. Assert the behavior and the contract; do not narrate how you reproduced it. A test fixture the AUTHOR added in their own diff can be named (it's their code), but still prefer the contract argument. Applies to `- answer:` and `- shorter_answer:`; `- context:` (display-only) can describe the repro freely.
- **Never signal that a private rulebook exists.** The knowledge bases behind a finding (the operator's `CLAUDE.md`, lazy files, team policies, internal conventions) are LOCAL and invisible to the author. Don't cite their existence with phrases like "our policy", "our convention", "our standard", "per our rules", "we require", "we only allow", "this violates policy". When a finding rests only on internal knowledge with no public doc, drop the appeal-to-authority entirely and just ask whether the choice was intended: "is that intended?" / "is the group grantee deliberate?" beats "our policy is users-only, so this needs sign-off". The observation (what the code does) is fair game; the internal rule justifying the concern is not.
- **Prefer a docs link in every comment, including the short one, and go find one when the point has a public source.** Short plus a doc URL is the ideal review comment: it lets the author verify the claim without asking and reads as thorough. If `- answer:` cites a rule / spec / standard, the shorter_answer MUST carry the same doc link, verbatim. When the finding rests on a public contract (a field, endpoint, status code, pagination shape) that `- answer:` didn't link, add the URL rather than omit it, as long as the doc genuinely backs the point (never fabricate a link or cite a page that doesn't support the claim). **URLs do not count toward any length limit** (the 50/75-char wrap rules ignore them), so brevity is never a reason to drop one. If the rule is internal-only with no public URL, state the position without citing it, do not name-drop internal-only rules.

### Reference examples

Real comments posted via this skill (deduped, with use counts) live in the
**`humanize`** skill at `~/.claude/skills/humanize/references/examples.md`
(this skill owns drafting, humanize owns the voice corpus). Read that file
before drafting, it's the canonical voice training set, and the `(×N)`
counts make overused phrasings visible so you avoid parroting them.

The list grows automatically: every successful post is recorded by step 7
below via humanize's `record_example.py`. Same text in the same category
bumps `(×N)`; new text appends a new bullet.

### Bad vs good

Robot:

> first hit per location goes one-by-one to GetJSON. that's 30 sequential roundtrips on a 30-location page. could batch it with GetManyJSON before the loop, the old 3-phase code already did.

Better, but still bot-flavoured. Human:

> could batch this with a GetManyJSON over the distinct ids before the loop. the old code was already doing that.

What changed: dropped the magnitude detail, dropped the long subordinate clause, dropped the colon-and-list rhythm. Same point, half the words.

### Be defensive on the author's choices

These comments go to a human on their own PR, and you're usually missing context they have. When a finding challenges a deliberate choice they made (an unusual API call, a resolution mechanism, a design decision), phrase it as a question or a request for their reasoning, not a verdict.

- **Ask, don't rule.** "could you point me to the docs for how X works?" beats "X is wrong". "is the group grantee already signed off?" beats "this violates policy". Leave them room to say "actually it works because Y" without having to first walk back your assertion.
- **The ask + what you checked is the whole comment. Stop there.** Don't append your reasoning chain, the mechanism you think is wrong, or your guesses at the real answer. The author doesn't need your internal analysis; they need the question and the doc you looked at, so they can reply with the thing you're missing. Cut every sentence after the ask that the author didn't need to answer it.
- **Assert only what you verified against a citable source.** If you have the doc/spec/line that proves it, state it plainly (and link it). For everything else, you're inferring, so ask.
- **Own the uncertainty in the wording.** "i can't find X in the docs, am i missing where it's sourced?" signals you looked and might be wrong, which is true. A flat "X doesn't exist" reads as certain and ages badly when they know something you don't.
- **Match the claim's strength to how you verified it, in the VERB.** State flatly ONLY what a citable source or a run you actually did proves. If you reasoned it from the code/spec but did NOT exercise the real system end-to-end, the claim is an inference, so hedge it in the wording of the claim itself: "looks account-wide", "would dedupe", "not sure this will work for X", "i don't think this works when Y". Do NOT write the flat "it doesn't" / "these don't resolve" for something you only traced statically. Hedge in plain words: "not sure this will work", "don't think this works" read like a person; avoid the stiff/ai-sounding "this line holds", "does X hold", "this doesn't hold", "X is upheld". The hedge is one or two words, not a sentence. Do NOT bolt on a confessional tail ("i haven't run this against a live X, so i might be missing something") or a redundant closer ("worth a double-check before we rely on it?"): the confession also leaks how you verified (see the no-verification-setup rule), and the closer restates what the hedged verb already said. A hedged claim + the doc link is a complete comment; the tail makes a clear point worse. Cut it.
- **A respectful ask, not a gotcha (and only when you need one).** Often the hedged claim + doc link stands on its own with no question at all. When a question IS the right close, it must not imply the author doesn't understand their own system: "is `/foo` actually X?" reads as "you clearly got your own api wrong". Prefer one that assumes they may know more than you: "have you seen this hold on a real multi-<thing> setup?" or "does it behave differently than i'm reading here?". Same information, no jab. Don't add a vague "worth a double-check?" closer, that's the redundant tail from the bullet above.
- **Compress length, never certainty (esp. in `- shorter_answer:`).** When you shorten a hedged finding, the hedge stays. Cutting "i don't think this holds because…" down to "this doesn't hold" is the exact failure to avoid: brevity must not upgrade an inference into a verdict. Keep it short AND appropriately tentative in both `- answer:` and `- shorter_answer:`, the hedge survives the cut even when everything else goes.
- This is about stance, not softening every line into mush. A verified nit is still stated directly. The defensiveness is reserved for challenges to the author's judgment, where being wrong-and-confident costs the most.

Worked example (challenging where a value is sourced). Over-explained:

> could you point me to the docs for how the clm base url comes back on the oauth token? i'm looking [here](link) and can't find an `api_base_url` field in the token response. `oauth2.Token.Extra` only reads fields that are in the token body, so if it's sourced somewhere else (maybe `/oauth/userinfo`?) that'd change where we read it.

Trimmed to just the ask + what you checked:

> could you point me to the docs for how the clm base url comes back on the oauth token? i'm looking [here](link) and can't find an `api_base_url` field in the token response.

What got cut: the `oauth2.Token.Extra` mechanism note and the `/oauth/userinfo` guess. Both are your analysis, not something the author needs in order to point you at the right doc. The link carries the "i actually looked" signal; the question carries the ask.

## Workflow

1. **Identify and route.** Walk the routing tree above:
   - If the user is replying to an existing thread (gave a comment URL, said "reply to <reviewer>", "answer this comment") → **reply**. Need: comment URL or note id.
   - Otherwise it's a NEW comment. Does the feedback target a specific file/line of code?
     - Yes → **line comment**. If the user didn't give a line, ask. If they gave a file but not a line, read the file and pick the right line. Don't fall back to top-level just because the line is unknown.
     - No (genuinely MR-wide) → **top-level MR/PR comment**.

   Pick the platform from the URL: github.com → gh, gitlab.* → glab. Ask if unclear.

   **Then check the target is still open BEFORE drafting anything.** A comment on an already-merged PR/MR is pointless (nobody's going to act on it), so guard first and don't waste draft work:
   - GitHub: `gh pr view <N> --repo <owner>/<repo> --json state,mergedAt`. If `state` is `MERGED` or `mergedAt` is non-null → STOP. Tell the operator the PR is already merged, name it (`<owner>/<repo>#<N>`), and do NOT draft, do NOT open the qa pane, do NOT post.
   - GitLab: `glab mr view <IID> --output json | jq -r .state`. If it's `merged` → STOP the same way.
   - A CLOSED-but-unmerged PR/MR is usually also not worth a comment; say so and ask the operator before proceeding rather than stopping outright.
   - This is an early stop so no draft work is wasted. If a run is long-lived, re-checking merge state right before the post (step 6) is fine too, but the early guard is the one that matters.

2. **Read the code.** For a reply, fetch the original with `gh api repos/OWNER/REPO/pulls/comments/COMMENT_ID` (GitHub) or `glab api projects/PROJECT_ID/merge_requests/MR_IID/notes/NOTE_ID` (GitLab) and read the file. For a new line comment, just read the file at the target line. Don't draft blind.

   For a reply, also capture the original commenter's login (`.user.login` on GitHub, `.author.username` on GitLab) — it goes in the block's `- reviewer:` bullet (see block shape below) so the operator can tell who they're answering without cross-referencing the thread id.

   Also capture the posted date of the comment being replied to (`.created_at` on GitHub, `.created_at` on GitLab) for the block's `- posted:` bullet. Take the date only (`YYYY-MM-DD`), and append ` (today)` when it equals the current date (`date +%F`) so the operator can tell at a glance whether the thread is fresh or old. For a re-upped thread (the reviewer commented again after an earlier reply), use the date of the reviewer's most recent comment in the thread, not the root, since that latest comment is what the reply actually answers.

3. **Draft**, then invoke the **`humanize`** skill (via the Skill tool, don't just keep its rules in mind) for the base voice pass (brevity, plain words, simple grammar, no AI-slop, no em dashes). Layer the PR/MR-specific rules above (backticks, position-first, library naming) on top, humanize doesn't know about those. Skim humanize's [`references/examples.md`](../humanize/references/examples.md) for prior posts, reuse phrasings that fit, and pick a different shape if a candidate line already has a high `(×N)` count.

   **Reply confirming an already-applied fix: default to "done." or "fixed.", full stop. The operator picks the plain version 9 times out of 10, so that's the bar, not the exception.** This is the single most common way this skill over-writes. "Landed in a different file" is NOT by itself a reason to write more: the PR's Files Changed tab already shows every touched file, so the reviewer can see a test or a docs edit landed without the comment spelling out which file or what it says. Reserve extra detail for when the reviewer would otherwise have to guess at behavior or reasoning they can't get from the diff: a follow-up is owed, it isn't actually done, or the fix chose between two real options the reviewer would want to know about. When in doubt, ship the plain version.

   **Hard rule: a "done" reply is the word alone.** Do NOT append a commit SHA, a `file:line`, or a what-changed clause (`done, switched to get-by-id`, `done, extracted a helper (a8b2f6b)`). The operator has the diff and the Files-changed tab, and consistently strips that tail by hand, so stop generating it. The bare word is the default even when the fix was large or spanned several files. Add a clause only when the reviewer genuinely cannot verify it from the PR itself (a follow-up ticket number, a deliberate behavior tradeoff they need to sign off on), never to narrate what you did or to prove the work happened.

   **Hard rule: push before you post a "done"/"fixed" reply.** A reply claiming a fix is done, while the commit sits unpushed on the local branch, is a false claim to the reviewer, they open the PR and the code isn't there. Before posting any reply that asserts work is complete, confirm the branch HEAD is pushed to the remote (`git rev-parse HEAD` matches `git ls-remote <remote> <branch>`). If it isn't pushed, stop and push (or ask the operator to) first. This applies to the whole batch: never post the replies before the commit that backs them is on the remote.

   **When a longer `- answer:` genuinely earns its length, `- shorter_answer:` is still "done."/"fixed.", never `(no shorter version)`.** The plain form is virtually always postable on its own; the operator can swap to it with one edit. Only write `(no shorter version)` when losing the extra sentence would lose real information the reviewer needs (a follow-up ticket number, a genuine behavior tradeoff) and even "done." would be misleading.

   **If every block in a batch reduces to a plain "done."/"fixed.", skip the qa pane and post directly** (never in draft-only mode, which always opens the pane). Opening a pane, waiting for a "post" the operator has to type, just to confirm three "fixed."s is the exact overhead this shortcut exists to avoid (it's the same logic as the direct-dictation shortcut above, extended to the case where the SKILL, not the operator, arrived at the trivial text). Still resolve threads per the caller's convention and still record each posted body in step 7. First run the fit check (see "Fit check before a canned confirmation posts"): any target where "done"/"fixed" would be a question-dodge, an overclaim, or a change that never happened is held and surfaced, the rest still post. If even one block in the batch needs real content beyond "done"/"fixed", open the pane for the whole batch as usual — don't split into "post these trivial ones now, pane the rest," that's more overhead, not less.

4. **(Optional) Fact-check with subagents.** Run this only when the draft makes specific claims — names a function, cites a line, asserts behaviour, says "the old code did X", quotes a number. Skip for opinion replies ("i'd keep this", "agree, that's cleaner").

   Spawn one agent per fact. Each gets:
   - The full draft.
   - One claim to check.
   - The files to read.
   - Output: `VERIFIED` / `FALSE` / `NUANCED` plus a short justification with line numbers.

   How to split claims: every verb you can grep or read code to check is its own claim. "X goes one-by-one to GetJSON" is one claim. "GetManyJSON exists and works as a drop-in" is another. "the old code was doing this" is a third (check git for pre-PR state).

   If any claim comes back `FALSE`, rewrite to drop or fix it before confirming. If `NUANCED`, decide: does the nuance change meaning (rewrite) or is it pedantic (leave it, mention to the user when confirming).

5. **Surface the draft in an editable qa pane (MANDATORY, never optional).** This applies to EVERY draft — one comment or many.

   **HARD GATE — run the helper BEFORE anything else in this step.** The very first action of drafting is to write the draft file and run `open-qa-pane.sh`. You may NOT print a draft in chat, call `AskUserQuestion`, or ask the operator to confirm until the helper has run and printed `opened pane <id>` or `reused pane <id>`. There is exactly one legitimate way to reach a non-pane surface: the helper itself exits `3` (see fallback). If you catch yourself about to show a draft in chat or open an `AskUserQuestion` picker without having run the helper this turn, STOP — that is the exact bug this gate exists to prevent. Run the helper.

   Write the draft(s) to the single draft file described in `references/draft-file-format.md` (one `---`-delimited block per comment; the format is identical whether there's one block or ten), then open it:

   ```bash
   ~/.claude/skills/qa/scripts/open-qa-pane.sh /tmp/add-comment-drafts-<REPO>-<PR>-<TS>.md
   ```

   Check the exit code and stdout every time:
   - prints `opened pane <id>` or `reused pane <id>` (exit `0`) → the pane is up. Surface a one-line "edit `- answer:` then say 'post'" note in chat and STOP (in draft-only mode, return to the caller instead). The operator edits in their editor, drops blocks with `SKIP`, and says "post" when ready; you then re-read the file and post the survivors (step 6). Do NOT call `AskUserQuestion`. Do NOT poll. Do NOT re-prompt.
   - exits `3` → no tmux AND no `$TERMINAL`. This is the ONLY case where `AskUserQuestion` is allowed as the draft surface: confirm with a single `AskUserQuestion` showing the verbatim body of each block, options "Post it" / "Revise".
   - any other non-zero exit → the pane failed to open for an unexpected reason. Report the stderr to the operator and fix it; do NOT silently fall back to chat or `AskUserQuestion` as if it were the exit-`3` case.

   **Do not substitute inline chat for the pane.** Printing the draft body in the chat response is NOT "surfacing the draft" — it bypasses the editable file the operator relies on. Even a single one-line reply goes through the pane. The only text this step puts in chat is the one-line "edit then say 'post'" pointer after the helper succeeds.

   **MANDATORY per-batch confirmation.** Earlier confirmations in the same session do NOT carry over to a new batch. A high-level instruction like "go ahead with the replies" or "post them" without the user seeing the verbatim draft text is NOT confirmation — surface the drafts in the pane again and wait for a fresh "post". Even when a plan was approved earlier with summary descriptions (e.g. "reply with `done`"), the operator sees the actual text in the pane once more before anything posts.

6. **Post.** Read [`references/post.md`](references/post.md) first: it has the `gh`/`glab` recipes for replies, line comments and top-level comments, and the re-read-the-draft-file rules. Post only after the operator's "post" on the verbatim draft (never in draft-only mode). Run the fit check before any canned body.

7. **Record the example** after every successful post (`references/post.md`, step 7). **7b.** Run any project post-post hook. **8.** Open the first posted URL of the session in `$BROWSER`. **9.** Report the URL(s). Details for all four are in `references/post.md`.

## qa draft pane (the one draft surface, single or batch)

The editable draft file surfaced by the **qa** skill's helper is the draft surface for EVERY invocation — one comment or a whole batch. This is not a batch-only or "when tmux is available" convenience; it is the mandatory path (step 5). An editable file beats an `AskUserQuestion` picker every time: the operator can tweak wording, drop blocks, or `SKIP` the ones they don't want in a normal editor instead of a modal. The helper handles both surfaces — a sibling tmux pane when `$TMUX` is set, a fresh `$TERMINAL` window when it isn't — so "no tmux" is NOT a reason to skip the pane.

`AskUserQuestion` is the fallback ONLY when the qa helper exits `3` (neither tmux NOR `$TERMINAL` available):

- **N ≤ 2** → single `AskUserQuestion` showing a comment-id → reply table with the **verbatim** body for each.
- **N > 2** → still surface the drafts, but stack them in one `AskUserQuestion` prompt with the verbatim bodies. Warn the user inline that editing isn't possible without tmux or `$TERMINAL`.

Either way, the user's "post" decision happens AFTER they see the verbatim bodies. Skip per-reply confirmation and fact-checking once they say go. Each successful post still records to humanize's `references/examples.md`.

The confirmation is REQUIRED, not optional. A prior plan listing reply intent in summary form (e.g. "reply 'done' to threads X/Y/Z") is not a substitute — the bodies must be shown literally in the pane. If the user said "go ahead" or "do it" without seeing the bodies, surface them and wait.

### Draft file format

The file shape (header, block shapes, bullet semantics, the 75-column wrap, the worked example) is in [`references/draft-file-format.md`](references/draft-file-format.md). Read it before writing a draft file. Rules that stay here: one file with one block per comment, never one file per finding, never a separate tmux window, `- answer:` is always the last bullet, and the pane is the confirmation surface (the operator's "post" is the go signal, no `AskUserQuestion` unless the helper exits `3`). Append to the same session's draft file instead of creating a second one, and revise against the file's current on-disk state.

## Common failure modes

- **Sounding like an LLM (em dashes, big words, long sentences, over-explaining).** This is `humanize`'s job, if a draft still reads this way after step 3, the humanize pass got skipped or didn't take.
- **Too agreeable on replies.** This skill is for pushback or clarification. If you're accepting the suggestion, just make the code change.
- **Drafting on an already-merged PR/MR.** Check merge state at step 1 (`gh pr view --json state,mergedAt` / `glab mr view --output json | jq -r .state`) before drafting. If it's merged, stop and tell the operator; a comment after merge is pointless.
- **Posting before confirmation.** Never post before the operator sees the verbatim draft. The draft always goes to the qa pane first (step 5); `AskUserQuestion` is only the no-tmux-no-`$TERMINAL` fallback.
- **Confirming a draft inline or via an `AskUserQuestion` picker when a pane could open.** The qa pane is mandatory for one comment or many; opening a picker (or just printing the draft in chat) while tmux/`$TERMINAL` is available is wrong.
- **Skipping the file read.** A draft that doesn't engage with the actual code looks generic.
- **Skipping fact-check on factual drafts.** A subtly-wrong claim is worse than a longer comment.
- **Wrong endpoint.** GitHub replies need `in_reply_to`. GitHub new line comments need `commit_id`+`path`+`line`. GitLab new line comments need the full `position` object (base_sha+head_sha+start_sha+path+line). Mixing them returns 422.
- **Wrong tool.** `gh` doesn't talk to GitLab and `glab` doesn't talk to GitHub. Pick from the URL.
- **Posting code feedback as a top-level MR/PR comment.** If the comment is about a specific file, function, line, or diff hunk, it MUST be a line comment. Top-level is for MR-wide feedback only. Concrete check: if the draft says "this", "here", "line N", or names a symbol from the diff, find the line and post there.
- **Line comment anchored on the wrong line.** The anchor is on a line that doesn't demonstrate the issue the comment is about (typical failure: the comment mentions a specific function like `o.client.CreateUser(...)` but the anchor is on an unrelated validation guard several lines earlier because that was the first `+` line in the block). Concrete check before posting: read the anchor line's code, restate what it does in one sentence, then re-read the comment. If they don't naturally connect ("this line does X, comment is about Y where X is Y"), the anchor is wrong. Fix it before the post, not after — a mis-anchored comment surfaces on the wrong construct in the reviewer's UI and looks like an LLM stapling.
- **Bare code identifiers instead of backticks.** Function names, type names, error codes, gRPC codes, field names, package paths all need `` `backticks` `` in the posted body. GitHub renders them as monospace; without backticks they blend into prose and the reader has to squint. See the Voice section's backtick rule.
- **Zsh globbing the `position[...]` brackets in glab.** Quote the whole `-F "position[key]=value"` argument. Unquoted, zsh hits "no matches found" and the curl never runs.
- **Fragile shell loops over comment/PR fields.** When iterating comment ids, thread ids, or PR numbers in the shell, never lean on `for x in $var` word-splitting or `set -- $line` positional splitting. An empty or space-containing field mis-parses silently: an empty PR number builds `.../pulls//comments` and 404s, a two-word value shifts every later field by one. Instead emit one JSON object per row with `gh api ... --jq` and consume it with `while IFS= read -r ...`, or capture each field into an explicitly named variable (`local repo=$1 num=$2`) and quote every expansion. If a loop returns a "Not Found" or an off-by-one field, this is the first thing to check.

## When NOT to use this skill

- The user wants a long, formal response. Use plain composition.
- The user is accepting the suggestion. Skip the comment, do the code change.
- The user wants a regular code comment in a file. This skill is for PR/MR review comments only.