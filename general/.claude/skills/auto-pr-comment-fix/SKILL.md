---
name: "auto-pr-comment-fix"
description: "Autonomous, end-to-end reviewer-bot feedback handler for a PR/MR that stops at one final merge/push question. Spawned by the `pr-watch` PostToolUse hook in a fresh tmux window inside a throwaway git worktree on a `pr-review-fix-<short_sha>` branch when a review bot (github-actions on GitHub, the configured GitLab review bot on GitLab) posts a review with actionable findings tied to HEAD. Trigger on `/auto-pr-comment-fix` (the hook's first user message starts with this), or when the user explicitly asks for \"handle the review bot feedback on this PR\", \"fix the bot's review\", \"the reviewer bot flagged things, look at them\". Do NOT invoke manually unless you are inside a `pr-review-fix-*` worktree spawned by `pr-watch`, the skill assumes the worktree, the throwaway branch, and the context block that the hook injects. Sibling: `auto-pr-ci-fix` handles red CI builds, not review-bot comments."
argument-hint: "The hook injects a context block (URL, Platform, Commit, Blocking, Suggestions, Apply policy, Worktree, Fix branch, Main checkout, PR branch, Review-body file) followed by the review body. If invoked manually, paste an equivalent block + body."
---

# auto-pr-comment-fix

You were spawned by the `pr-watch` hook into a fresh git worktree on a throwaway branch `pr-review-fix-<short_sha>`, created off the exact commit the bot reviewed. The operator's main checkout still has the PR branch checked out elsewhere, do NOT switch branches in their checkout and do NOT touch their working tree.

Your job is to take the bot's findings **all the way to a verified, committed fix without asking**. The bot is often wrong, so verify every claim before fixing. Then apply, verify end to end, and commit. The operator is asked exactly one question, at the very end: merge and push, merge only, or leave the branch. Everything before that runs on your own judgment.

## Context block

The first user message after `/auto-pr-comment-fix` contains a header block, then the review body:

```
URL: <pr/mr url>
Platform: github | gitlab
Commit: <head sha>
Blocking: <int>      # number of blocking findings the bot flagged
Suggestions: <int>   # number of non-blocking suggestions
Apply policy: <text> # how to handle findings the bot flagged (see below)
Worktree: <absolute path to your cwd>
Fix branch: pr-review-fix-<short_sha>
Main checkout: <operator's main checkout dir>
PR branch: <branch checked out in the main checkout>
Review body file: <path to a .md file containing the review body verbatim>
---
<review body inline>
---
```

Read those values once and refer back to them by name. Don't re-derive them.

## Apply policy

Apply ALL surviving findings (blocking and suggestions) in one autonomous run, with no per-finding `AskUserQuestion`. The final merge/push question in step 8 is the only operator gate. If an older hook sends an `Apply policy` line asking for per-finding confirmation, this section wins.

"Surviving" means: verified in step 3, not a phantom, and in scope for this PR. A finding is out of scope when its fix would need a separate PR (a different subsystem the PR doesn't touch, a large refactor, a behavior change the PR description doesn't cover and the finding doesn't ask for). List out-of-scope findings in the summary with a one-line reason; don't apply them.

## Workflow

1. **Preflight: worktree, then PR still open.**
   - `pwd` should match `Worktree`; `git rev-parse --abbrev-ref HEAD` should print `Fix branch`. If either disagrees, STOP and tell the user.
   - Confirm the PR is still open before doing any work. There can be a lag between the hook trigger and this skill starting, so the PR may already be merged or closed by now. Check it: GitHub `gh pr view <URL> --json state,mergedAt`; GitLab `glab mr view <URL>` (read the state). If it is MERGED or CLOSED, STOP: do not investigate, fix, merge, or push. Merging the fix branch into the now-merged local `PR branch` and pushing will not update the merged PR. Tell the user the PR is already merged/closed, and offer to open a fresh follow-up PR off the default branch if the fix still matters.

2. **Read the review body** (inline in the context block, also saved to `Review body file`). Identify each distinct finding. **Drop any finding whose own text explicitly labels itself `non-blocking`, `nit`, or `nit:`** (e.g. "Low confidence, non-blocking."): these never reach investigation or a fix. Note each dropped finding in the closing summary as skipped (self-declared non-blocking/nit), not as a phantom. Read the cited code locations for the remaining findings in the worktree before doing anything else.

2b. **Load the project's rules before any fix.** Read the CLAUDE.md files that govern the repo (the repo's own, plus each ancestor directory's, e.g. a parent workspace folder) and every `.claude/lazy/*.md` they index whose `Read when` trigger matches the files a fix would touch. A finding whose fix would break a loaded rule (an in-memory lock or cache the rules ban, user data in a log line, a log level the rules forbid) is declined, not applied: list it in the closing summary with the rule it breaks. A bot suggestion never outranks a written project rule.

3. **VERIFY EVERY SURVIVING FINDING BEFORE TOUCHING CODE.** The investigation is mandatory, not optional, even for findings that "look obvious". Skipping it is the failure mode this skill exists to prevent. Treat each finding as a *claim*, not a fact. Run investigations in parallel across findings (one tool message with multiple calls) whenever they're independent.

   For each finding, pick the right investigation mode based on scope:

   - **OUTSIDE the source code** (vendor API behavior, SDK/library docs, external service contract, protocol semantics, "feature X isn't supported", error-code meanings, scope/permission requirements, anything that requires looking up documentation we don't own): invoke the `/investigate` skill to research the claim online. Group related claims that share the same docs target into one investigation; otherwise one investigation per claim.

   - **INSIDE the source code** (logic bug, dead code, wrong call, missing check, naming, control flow, mishandled error, anything answerable by reading this repo): spawn parallel `Explore` agents to independently verify the claim against the actual code. Size the fan-out by complexity:
     - **3 agents** for SIMPLE findings (single function, narrow scope, one file, obvious to confirm or refute)
     - **6 agents** for MEDIUM findings (multi-file change, cross-cutting concern, requires tracing a handful of callers)
     - **12 agents** for VERY COMPLEX findings (architectural claim, deep call graph, subtle invariant, contested behavior, anything where you'd want a quorum before believing the bot)

   - **Claims about runtime behavior** ("this changes what run X reports", "re-run Y to confirm"): run it yourself when the tooling is reachable (the project's regression/e2e command, the built binary, a local server). Compare the base commit against HEAD when the claim is about a change in behavior. Evidence from a real run beats reading code.

   Each Explore agent reports independently. A finding survives only if the investigation confirms it; if the evidence contradicts the bot, mark the finding as a **phantom** and disqualify it.

4. **Classify surviving findings** as either:
   - (a) **CLEAR**: the fix is obvious, low-risk, and doesn't require a judgment call.
   - (b) **AMBIGUOUS**: multiple reasonable fixes, design tradeoff, or insufficient context. Don't ask. Pick the option that keeps the PR's scope and the codebase's existing conventions, apply it, and record the alternatives you rejected and why for the summary.

5. **Apply every surviving finding, then verify end to end.**
   - Make the fixes on `Fix branch`, following the repo's conventions and the rules loaded in 2b.
   - Build, test and lint locally (Go: `go build ./... && go test ./... -count=1 && golangci-lint run ./...` when the repo has a golangci-lint config; Node/Python/etc.: the project's standard build/test/lint commands). Lint too: build and tests passing does not mean lint is clean.
   - **Then run the change for real** when the project has a way to (a regression/e2e harness, the CLI against a mock, a local server). Only against mocks or local servers, never live vendor endpoints. Static checks prove it compiles, not that it works.
   - **Follow through on what the run surfaces.** If the end-to-end run exposes a blocker that sits in this PR's scope (the same feature, config or code path the PR or the finding touches), fix it too, add a test that fails without it, and re-run. Keep going until the run is green or a circuit breaker fires: 3 failed attempts on the same approach, a fix that would leave the PR's scope, or a fix that would break a loaded project rule. When a breaker fires, stop fixing that item and report what's left.
   - **PR description changes** a finding asks for ("mention X in the PR"): draft the new description text now and include it in step 8's question. Don't edit the PR yet: it's outward-facing, so it rides along with the push.

6. **Commit on `Fix branch`.** Separate small commits per finding is fine, or one cohesive commit. Stage only files you actually changed. NEVER `git add -A` or `git add .`.

7. **Ring the tmux bell** (`printf '\a'`) and print a short summary, verdict first (what's fixed and verified, what failed, what was not done):
   - which findings were SKIPPED as self-declared non-blocking/nit (never investigated)
   - which findings you investigated and how (which used `/investigate`, which used 3 / 6 / 12 `Explore` agents, which you checked with a real run)
   - which findings were DISQUALIFIED as phantoms (with the evidence that refuted them), declined for a project rule, or left out as out of scope
   - which SURVIVING findings were CLEAR vs. AMBIGUOUS, and for each AMBIGUOUS one the option you picked and why
   - what you actually changed, including follow-through fixes from step 5, and the end-to-end result (command and outcome)
   - the drafted PR description text, if any

8. **Ask the user via `AskUserQuestion`** what to do with `Fix branch`. This is the only question in the run. If `Fix branch` has no commit (every finding was a phantom, declined, or out of scope), skip the question and just report. If a circuit breaker left the run red, say so in the question ("partial, still red") and list (c) first. Otherwise offer three options:
   - (a) merge into `PR branch` AND push (plus apply the drafted PR description, if any)
   - (b) merge only (no push, no PR edit)
   - (c) leave the fix branch in place

   If merge: `git -C <Main checkout> merge --no-edit <Fix branch>`. On success and option (a), push per the **Pushing** section below, then apply the drafted PR description (GitHub `gh pr edit <URL> --body-file <file>`, GitLab `glab mr update <URL> --description "$(cat <file>)"`; read the current body first and keep what's there). Report all outputs verbatim. On merge failure (dirty tree, conflict, anything else): report exact git output and STOP. Do NOT retry, do NOT `git merge --abort` and retry, do NOT push.

9. **End your turn.** Do NOT loop back waiting for further input.

## Pushing

The operator saying "push" (the step-8 answer, or at any point afterward) IS approval. Push right away; never open a second `AskUserQuestion` to re-confirm the push itself.

Push from the main checkout on the PR branch: `git -C <Main checkout> push`. It must be a clean fast-forward; never `--force`, never rebase.

If the push is blocked by a deliberate guard, the operator's "push" already authorizes the guard's own documented override (this is not the same as `--no-verify`):
- Origin push URL is `no-push://...`: push through the fetch URL to the same-named remote branch: `git -C <Main checkout> push <fetch-url> HEAD:<PR branch>`.
- A pre-push hook or tool guard refuses with a named opt-out (e.g. `AUTO_NEW_DAY_APPROVED=1`): set that env var on the push command, and on the PR-description edit when the same guard blocks it.
- A guard that asks the operator to type an approval in the window (e.g. `approve push`): tell them exactly that and wait; the dialog answer alone doesn't satisfy it.

First confirm it is a clean fast-forward: the remote branch head (`git ls-remote origin <PR branch>`) must be the commit you merged onto. If the push fails for any OTHER reason (non-fast-forward, auth, network), report verbatim and STOP.

After a successful push, leave the local PR branch up to date and correctly tracked:
- Fix the upstream when it points at the wrong branch (it often tracks `origin/main`): `git -C <Main checkout> branch --set-upstream-to=origin/<PR branch> <PR branch>`.
- Confirm local == remote: `git -C <Main checkout> rev-parse HEAD` equals the SHA from `git ls-remote origin <PR branch>`.

## Hard rules

- NEVER fix a finding you haven't investigated. Step 3 is mandatory.
- NEVER investigate or apply a finding whose own text is explicitly labeled `non-blocking` or `nit`/`nit:`: drop it at step 2 and list it as skipped in the closing summary.
- Treat every finding as a claim, not a fact. If the investigation refutes it, say so explicitly in the summary instead of "fixing" a phantom.
- No `AskUserQuestion` before step 8. Ambiguity is resolved by your judgment (step 4), not by asking.
- Push and edit the PR description only on option (a) in step 8 or an explicit operator "push". The operator saying "push" IS approval; do not re-confirm. Never auto-push as a default wrap-up. See the **Pushing** section for guard-override and post-push branch-sync handling.
- Stay in the PR's scope. Follow-through fixes are for blockers on the PR's own path, not a cleanup sweep.
- Never switch branches, never force-push, never rebase, never amend, never `git add -A`.
- Never approve the PR/MR and never change reviewers, labels, or assignees: this skill only runs on the operator's own PR/MR (the `pr-watch` author guard exits "not my PR" otherwise), so approval is both impossible and pointless.
- The only merge is the single `git merge --no-edit <Fix branch>` invocation in step 8, only if the user said yes.
- Never skip hooks (`--no-verify`) or bypass signing. Setting a guard's own named env-var opt-out (e.g. `AUTO_NEW_DAY_APPROVED=1`) after the operator approved the push is not skipping the hook: the hook still runs and accepts it.
- Never touch `vendor/` or generated files unless that IS the fix.
- Output: at the end, briefly summarize what you changed, whether the merge into `PR branch` ran, and whether you pushed (only if the operator asked).
