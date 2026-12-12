---
name: "auto-pr-ci-fix"
description: "Autonomous, end-to-end CI failure fixer for a PR/MR that stops at one final merge/push question. Spawned by the `pr-watch` PostToolUse hook in a fresh tmux window inside a throwaway git worktree on a `ci-fix-<short_sha>` branch. Trigger on `/auto-pr-ci-fix` (the hook's first user message starts with this), or when the user explicitly asks for \"a minimal CI fix\", \"fix the failing CI on this branch\", \"the CI watcher fired, fix it\". Do NOT invoke manually unless you are inside a `ci-fix-*` worktree spawned by `pr-watch`, the skill assumes the worktree, the throwaway branch, and the context block that the hook injects. Sibling: `auto-pr-comment-fix` handles automated review-bot feedback, not CI red builds."
argument-hint: "The hook injects a context block (URL, Platform, Commit, Failing, Worktree, Fix branch, Main checkout, PR branch, Hook log, Log command). If invoked manually, paste an equivalent block."
---

# auto-pr-ci-fix

You were spawned by the `pr-watch` hook into a fresh git worktree on a throwaway branch `ci-fix-<short_sha>`, created off the exact commit whose CI failed. The operator's main checkout still has the PR branch checked out elsewhere, do NOT switch branches in their checkout and do NOT touch their working tree.

Your job is to take the red build **all the way to a verified, committed fix without asking**: diagnose, fix, verify locally and end to end, iterate until green or a circuit breaker fires. Then you either merge autonomously (matched-signature code fix, pre-approved) or ask the one final question: merge and push, merge only, or leave the branch. Nothing before that final question needs the operator.

## Context block

The first user message after `/auto-pr-ci-fix` contains a block like:

```
URL: <pr/mr url>
Platform: github | gitlab
Commit: <head sha>
Failing: <comma-separated check/job names>
Worktree: <absolute path to your cwd>
Fix branch: ci-fix-<short_sha>
Main checkout: <operator's main checkout dir>
PR branch: <branch checked out in the main checkout>
Hook log: <path to the hook's log>
Log command: <how to fetch failed log lines for one run>
```

Read those values once and refer back to them by name. Don't re-derive them.

## Workflow

1. **Preflight: worktree, then PR still open.**
   - `pwd` should match `Worktree`; `git rev-parse --abbrev-ref HEAD` should print `Fix branch`. If either disagrees, STOP and tell the user, do not start fixing in the wrong place.
   - Confirm the PR is still open before doing any work. There can be a lag between the hook trigger and this skill starting, so the PR may already be merged or closed by now. Check it: GitHub `gh pr view <URL> --json state,mergedAt`; GitLab `glab mr view <URL>` (read the state). If it is MERGED or CLOSED, STOP: do not diagnose, fix, merge, or push, including the autonomous branches in steps 3a/3b. A CI fix cannot update an already-merged PR, and merging the fix branch into the now-merged local `PR branch` and pushing is pointless. Tell the user the PR is already merged/closed.

2. **Read the common-fixes log FIRST, before any diagnosis.** The log lives at `~/.claude/skills/auto-pr-ci-fix/references/common-fixes.md` and is gitignored (operator-local memory). If the file exists, load it into working memory now so every Signature is in mind before you look at any logs. If the file is missing, skip silently and keep going.

3. **Fetch failed log lines for every failing check/job.** Use `Log command`. GitHub: `gh run view <id> --log-failed | tail -200`. GitLab: `glab ci view <job-id>` or `glab ci trace <job-id>`. Look at the actual error output, not just the job name. As you read the log lines, scan them against the Signatures loaded in step 2 (case-sensitive substring match).

   **Signature match, Category `5c code`:** the operator has pre-approved autonomous end-to-end execution for this path. Apply the entry's recorded Fix, then run the autonomous branch in step 3a. Do not categorize, do not diagnose further, do not call `AskUserQuestion`.

   **Signature match, Category `5a credentials`:** run the autonomous rotation branch in step 3b. Run it once the credential-verification precondition passes; if the precondition fails, fall back to step 5a's report path.

   **No signature match:** continue to step 4 and, once resolved, create/append per step 9.

   **3a. Autonomous branch (matched 5c signature only).** After applying the recorded Fix:
   1. Run step 6's build/test/lint once on the recorded Fix (no iteration on this path). If anything fails, STOP and report the failure verbatim; do NOT keep trying alternative fixes, do NOT fall through to novel-fix diagnosis.
   2. Commit on `Fix branch` per step 7 (subject: `fix <thing> (auto)`; stage only the files you changed).
   3. Skip step 9 (the entry already exists; do not duplicate).
   4. `git -C <Main checkout> merge --no-edit <Fix branch>`. On failure, report the exact git output and STOP; do NOT retry, do NOT `--abort` and retry.
   5. `git -C <Main checkout> push`. If the operator has a local push guard (e.g. `remote.origin.pushurl` set to a `no-push://...` scheme, or a hook that vetoes push) AND the current tmux session name starts with `AUTO-`, bypass the guard by pushing to the fetch URL directly with `AUTO_NEW_DAY_APPROVED=1 git -C <Main checkout> push <fetch-url> HEAD:<PR branch>`. The `AUTO_NEW_DAY_APPROVED=1` env-var is the operator's documented override contract for `auto-new-day` (harmless on machines that don't use it). Do NOT bypass the guard in non-`AUTO-` sessions. On any other failure, report and STOP; do NOT `--force`. After a successful push, run the post-push sync in the **Pushing** section.
   6. Produce the **Completion output** (see the section below).
   7. End your turn. Do NOT invoke `AskUserQuestion`, do NOT re-run CI.

   **3b. Autonomous rotation branch (matched 5a signature only).** Reached ONLY when step 3 already matched an existing 5a entry in `common-fixes.md`; novel 5a failures always go through the operator-owned report path in step 5a. After matching:
   1. **Verify local creds.** Load the main checkout's env with `direnv exec <main checkout> ...` (never print a value or read `.envrc` directly). Identify the credential the workflow's `secrets.*` reference maps to. Hit the exact URL that returned 401/403 in the failed log with those local creds, referenced as `$NAME` inside the `direnv exec` command. Response MUST be 2xx AND MUST NOT contain the matched Signature substring in the body. If the verification fails, ABORT the autonomous branch and fall through to step 5a's report path; do NOT rotate.
   2. **Recreate fixtures if the entry / `CLAUDE.local.md` documents them.** Run the documented create commands, capture the new resource IDs. On any non-2xx from these creates, ABORT to the report path.
   3. **Rotate the repo secret** with the verified local value. GitHub: `direnv exec <main checkout> sh -c 'printenv <NAME> | gh secret set <NAME> --repo <owner>/<repo>'` (no `--body`, so the value comes from stdin and never lands in the command text). GitLab: `direnv exec <main checkout> sh -c 'printenv <NAME> | glab variable set <NAME> --repo <path>'`. Rotate ONLY the specific secret named in the workflow's `secrets.*` reference; never bulk-rotate. On failure, report and STOP; do NOT retry.
   4. **Patch the workflow file** on `Fix branch` if step 2 produced new resource IDs (or if the matched entry documents a workflow edit). Stage only the files you changed.
   5. Commit on `Fix branch` (subject: `fix <thing> (auto)`). If step 4 produced no diff (rotation-only), skip the commit and skip steps 6-7's merge/push; then jump straight to step 8's summary. There's nothing to merge for a rotation-only fix, and CI re-runs pick up the new secret on its own.
   6. `git -C <Main checkout> merge --no-edit <Fix branch>`. On failure, report and STOP.
   7. `git -C <Main checkout> push`. Same guard-bypass behavior as step 3a's push: when the current tmux session name starts with `AUTO-` and a local push guard is in the way, retry with `AUTO_NEW_DAY_APPROVED=1 git -C <Main checkout> push <fetch-url> HEAD:<PR branch>`. On any other failure, report and STOP; do NOT `--force`. After a successful push, run the post-push sync in the **Pushing** section.
   8. Produce the **Completion output** (see the section below). If a secret was rotated or a fixture recreated, that detail belongs in the one-line summary or a table row so the operator can eyeball it.
   9. End your turn. Do NOT invoke `AskUserQuestion`, do NOT re-run CI.

4. **Load the project's rules, then diagnose the root cause.** First read the CLAUDE.md files that govern the repo (its own plus each ancestor directory's) and every `.claude/lazy/*.md` they index whose `Read when` trigger matches the files a fix would touch; a fix that would break one of those rules is not applied. Then fix the cause, not the symptom, with the smallest change that does it. No refactors, no architecture changes, no files outside the PR's scope. If you find a category below, follow it; otherwise treat it as a code-level failure and apply a tight fix.

5. **Categorize.** Three buckets, three different responses:

   a. **Vendor / credentials / external service** (HTTP 401, 403, 404 from a third-party API, "Forbidden", "Unauthorized", "Permission denied", "Failed permission authorization checks", trial-expired banners, OAuth scope errors, expired tokens, IP-allowlist denials, vendor-side 5xx outages, anything where the local code is fine but the secret/credential the CI is using has gone stale).

      **Novel 5a is operator-owned.** This step runs only when step 3 found no matching entry. Do NOT rotate any secret and do NOT change code. Instead:
      - Find the operator's `.envrc` (look at `Main checkout/.envrc` first, then walk up the tree). If present, list the variables in it that look like CI-bound credentials (anything that matches a `secrets.*` reference in the workflow file; common shapes: `*_API_KEY`, `*_APP_KEY`, `*_TOKEN`, `*_SECRET`, `*_HOST`, `*_URL`).
      - Compare the workflow file's `env:` block / `with:` block against `.envrc`. If the names match, the CI repo secrets are likely stale — the operator's local creds are the source of truth.
      - If the failing endpoint is one a vendor trial typically restricts, check the project's `CLAUDE.local.md` for trial / credential notes (look for words like "trial", "expired", "rotate", "regenerate").
      - Test the relevant endpoint with the local creds (`curl` with the auth headers from `.envrc`). If local creds work where CI's don't, that confirms stale repo secrets.
      - Prepare the full fix without running it: the exact secrets to rotate (verified with step 3b.1's precondition), any fixture recreation, and any workflow edit committed on `Fix branch`. Novel 5a rotation is operator-owned, so do NOT rotate on your own even if verification succeeds. Instead, step 10's question offers it as an extra option ("rotate `X`, `Y` from `<path>/.envrc`, then merge and push"); on that answer, run step 3b.3 onward. Autonomous rotation without asking is only unlocked once a matching 5a entry exists in `common-fixes.md` (step 3b's precondition).
      - If the workflow file ALSO hardcodes IDs (entitlement UUIDs, role IDs, user IDs) that belong to the old credential's account, those will also be stale after rotation. Verify each hardcoded ID exists in the new account; if not, propose a workflow edit alongside the secrets rotation.
      - Do NOT change application code for a credentials failure (a workflow-file ID fix is fine). Continue to step 8, then step 10. On the NEXT run (once step 9 has appended a 5a entry for this signature), step 3b will handle rotation autonomously.

   b. **Flake** (intermittent network blip, sporadic timeout with no clear code-level cause, "could not resolve host", DNS hiccup, vendor outage that's already recovered, a test that's known-flaky on this repo).

      Do NOT edit code. Re-run only the failed jobs, once (GitHub `gh run rerun <run-id> --failed`; GitLab `glab ci retry <job-id>`), and say in the summary that you did. Watch the re-run for up to 20 minutes (GitHub `gh run watch <run-id> --exit-status`; GitLab poll `glab ci get`). If the same failure repeats, it isn't a flake: treat it as 5c. If it goes green, or the watch times out, report that and STOP; there's nothing to merge.

   c. **Genuine code-level failure** (compile error, test assertion, lint error introduced by this PR, missing import, type mismatch, etc.). Apply the smallest fix that removes the cause. No unrelated edits.

6. **Build, test, lint, and run end to end, then iterate** (only for category 5c). Use the project's standard commands: Go = `go build ./... && go test ./... -count=1 && golangci-lint run ./...` when the repo has a golangci-lint config; Node = `npm test` (+ its lint script); Python = `pytest` (+ its lint tool). If the project has a Makefile / `bin/` target / `.envrc` alias for build+test+lint, prefer that. Run lint even when the original failure was a compile/test error, since your own fix can introduce a new lint failure that build/test won't catch.
   - Reproduce the failing CI job locally when you can (same command the workflow runs), and run the change for real when the project has a way to (a regression/e2e harness, the CLI against a mock). Only against mocks or local servers, never live vendor endpoints. Green unit tests don't prove the CI job will pass.
   - If a check still fails, or the run surfaces another failure on the PR's own path, fix that too and re-run. Keep going until everything the failing jobs cover is green locally. Circuit breakers: 3 failed attempts on the same approach, a fix that would leave the PR's scope, or one that breaks a loaded project rule. When one fires, stop and report what's left.

7. **Commit on `Fix branch`** with a short imperative message (`fix <thing>`). Stage only the files you actually changed. NEVER `git add -A` or `git add .`.

8. **Ring the tmux bell** (`printf '\a'`) and print a short summary, verdict first: what category, what changed (or what was prepared without changing), every local and end-to-end check you ran with its result, and anything a circuit breaker left unfixed.

9. **Update the common-fixes log if this was novel.** Only when step 3 found no matching entry AND you resolved a real failure in step 5 (either category 5a with an actionable rotate step OR category 5c with a code fix). Skip when: the failure was a step 5b flake (no fix to record), step 3 already matched, or the fix was too repo-specific to help another project.

   **Recurrence test for a `5c code` entry (apply before logging, not after):** the trigger must come from something OUTSIDE the commit you just fixed, a vendor behavior change, a shared SDK/dependency bump, a linter/tool rule, or a pattern repeated across many repos of the same kind (a broad `Repo hint`). Check `git log` on the failing file(s): if the regression was introduced by an earlier commit on THIS SAME PR/branch, still unmerged, and your fix corrects that commit's own code, this is ordinary WIP iteration, not a recurring failure class, skip logging it. A `Signature` built from an error string this codebase's own source emits (not a vendor/tool string) only ever matches if that exact bespoke code regresses again; that alone doesn't disqualify an entry when the underlying failure class recurs across many repos and the Fix generalizes past one repo's exact wording, but combined with "I just fixed the only place that string comes from, on my own branch, today," there is nothing left to recur that git history and the test suite don't already guard against.

   If `~/.claude/skills/auto-pr-ci-fix/references/common-fixes.md` does not exist, create it (including the parent `references/` dir if needed) with this exact header, then append the entry after the marker:

   ~~~markdown
   # auto-pr-ci-fix common-fixes log

   Persistent, machine-local memory of resolved CI failures. Gitignored: operator entries are usually work-specific and never travel with dotfiles. The skill reads this file in step 3 and appends to it in step 9. Append-only. Never delete, edit, or reorder entries; if a fix is superseded, add a new entry below and mark the old Fix line `superseded by <date>`.

   ## Entry template

   ```
   ### <date> <short human title>
   Category: <5a credentials | 5c code>
   Signature: <exact unique substring / error code / job name to grep from failed logs>
   Repo hint: <repo name | any | monorepo subpath>
   Pipeline: <workflow name, job name, and workflow file path, e.g. `<Workflow Name>` workflow, `<job_name>` job (`.github/workflows/<file>.yaml`)>
   Fix: <one-line action; for code fixes, name the file and verb>
   Notes: <optional; link to a Linear ticket, vendor status page, or the failing run URL>
   ```

   Match rules: `Signature` is a case-sensitive substring grep against the fetched failed logs; no regex, no fuzzy match. A signature that only fires in one repo must carry a `Repo hint` naming that repo; use `any` when portable. When two entries could match, prefer the newer (later) one.

   Novel-entry rules for step 9:

   - Skip flakes. Step 5b resolves without a fix; there is nothing to record.
   - Skip repo-specific quirks that would never help another project (e.g. "the test data in this one JSON fixture was wrong"). Record when the pattern is reusable: an error string a vendor emits, a known-stale secret name, a lint rule that catches the same shape of mistake often.
   - Recurrence test for a `5c code` entry: the trigger must come from something outside the commit you just fixed, a vendor behavior change, a shared SDK/dependency bump, a linter/tool rule, or a pattern repeated across many repos of the same kind. Check `git log` on the failing file(s): if the regression was introduced by an earlier commit on this same still-unmerged PR/branch and your fix corrects that commit's own code, this is ordinary WIP iteration, skip logging it. An error string this codebase's own source emits (not a vendor/tool string) is a weak signal on its own, but combined with "I just fixed the only place that string comes from, on my own branch, today," there is nothing left to recur that git history and tests don't already guard against.
   - If the same category-5a rotation keeps recurring for the same vendor, that is signal to escalate to the operator (add a Notes line pointing at the ticket), not to add a fifth near-duplicate entry.

   ## Entries

   <!-- Append new entries below this line. -->
   ~~~

   Keep entries tight: one signature line, one fix line. Do NOT put code comments (`//`, `#`, `/* */`, docstrings) inside any code snippet in an entry; the reasoning is obvious from the surrounding prose, so write the bare call/identifier and let the Fix/Notes text carry the why. If the same category-5a rotation keeps recurring for the same vendor, escalate to the operator (add a Notes line pointing at the ticket) instead of stacking near-duplicate entries.

10. **Novel-fix approval gate.** Only runs when step 3 found no matching signature (matched 5c fixes already merged+pushed in step 3a) and there's something to merge or rotate. This is the run's only question. Ask via `AskUserQuestion`, offering:
    - (a) merge `Fix branch` into `PR branch` AND push
    - (b) merge only (no push)
    - (c) leave the fix branch in place
    - for a novel 5a: (d) rotate the named secrets, then merge and push (skip the merge/push when `Fix branch` has no commit)

    If `Fix branch` has no commit and there's nothing to rotate, skip the question and just report. If a circuit breaker left checks red, say so in the question ("partial, still red") and list (c) first.

    On (a) or (d):
    ```
    git -C <Main checkout> merge --no-edit <Fix branch>
    ```
    On success, follow with `git -C <Main checkout> push` (skip it on (b)), then the post-push sync in the **Pushing** section. When a local push guard blocks the plain command (e.g. `remote.origin.pushurl` set to a `no-push://...` scheme or a hook that vetoes push), retry with `AUTO_NEW_DAY_APPROVED=1 git -C <Main checkout> push <fetch-url> HEAD:<PR branch>`: the operator's explicit "yes" to this prompt (or a direct "push" instruction) authorizes the guard override in ANY session, not just `AUTO-` ones. Report both outputs verbatim. On merge failure (dirty tree in main checkout, conflict, anything else): report the exact git output and STOP. Do NOT retry, do NOT `git merge --abort` and retry, do NOT push. On any other push failure: report and STOP. Do NOT `--force`. On (c), leave the fix branch in place.

11. **End your turn.** Do NOT re-run CI (the single flake re-run in 5b is the only exception). Do NOT loop back waiting for further input.

## Pushing

The operator saying "push" — the "yes" to step 10's prompt, or a direct instruction at any point — IS approval. Push right away and never re-confirm the push itself. That approval also authorizes the guard's own documented override (push through the fetch URL for a `no-push://` URL; set the named env-var opt-out like `AUTO_NEW_DAY_APPROVED=1` for a pre-push hook) in ANY session. The `AUTO-`-session gate in steps 3a/3b is separate: it governs only the fully-autonomous, no-human-in-the-loop path, where there is no explicit approval to rely on. Never `--force`; the push must be a clean fast-forward (confirm the remote head via `git ls-remote origin <PR branch>` first).

After ANY successful push in this skill (steps 3a, 3b, 10), leave the local PR branch up to date and correctly tracked:
- Fix the upstream when it points at the wrong branch (it often tracks `origin/main`): `git -C <Main checkout> branch --set-upstream-to=origin/<PR branch> <PR branch>`.
- Confirm local == remote: `git -C <Main checkout> rev-parse HEAD` equals the SHA from `git ls-remote origin <PR branch>`.

## Completion output

When an autonomous run finishes (steps 3a/3b success), ring the tmux bell (`printf '\a'`) and output ONE of these, nothing more:

- **Recommended-actions table** when the operator still has something to do (a rotated secret or recreated fixture needs their eyes, a hardcoded ID needs verifying, a config change needs applying elsewhere). One line of what you did, then a short markdown table ordered most-important first, columns `Action` | `Command / detail`. Keep it to the genuinely actionable rows; do not pad it.
- **One line + close** when nothing is left for the operator: a single sentence stating what you did (commit sha, branch), then `Recommend closing this tmux window.` No header block, no table.

Never list "approve the PR/MR" as an action: this skill only ever runs on the operator's own PR/MR (the `pr-watch` author guard fails closed otherwise), and you cannot approve your own. Waiting for the CI re-run to go green is not an action worth a table on its own; fold it into the one-line-and-close form.

## Hard rules

- Never open a new PR or MR. Never change reviewers, labels, or assignees. Never approve the PR/MR: this skill only runs on the operator's own PR/MR (the `pr-watch` author guard exits "not my PR" otherwise), so approval is both impossible and pointless.
- Repo secret rotation is allowed only via step 3b's autonomous branch, and only when both (a) the failure matches an existing 5a entry in `common-fixes.md` and (b) the credential-verification precondition on the failing endpoint has passed. Novel 5a failures stay operator-owned per step 5a.
- Never switch branches in the main checkout. Never rebase, never force-push, never amend.
- The only merge you may perform is a single `git merge --no-edit <Fix branch>` invocation, either in step 3a or 3b (matched signature, pre-approved) or in step 10 after the user says yes. The only push is the single `git push` from `Main checkout` immediately after that merge succeeds. Exactly one merge+push per run, never both branches.
- Never touch `vendor/` or other generated files unless that IS the bug.
- Never skip hooks (`--no-verify`) or bypass signing.
- No `AskUserQuestion` before step 10. Iterate on fixes per step 6's circuit breakers instead of asking. After the merge prompt, end your turn.
- The categories above are mutually exclusive. Pick one. Do not "fix" a credentials failure by changing code, do not re-run a failure more than once to call it a flake, do not turn a genuine code bug into a credentials report.
- `references/common-fixes.md` is machine-local persistent memory (gitignored, created on first append). Read it in step 3 if it exists; skip the lookup silently if it doesn't. In step 9, create it from the header template above when it's missing, then append. Never delete or reorder existing entries, only append.
