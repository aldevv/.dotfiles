# Changelog

Newest first. One entry per `.claude-plugin/plugin.json` version; the pre-commit check (`scripts/check-changelog.sh`) refuses a commit that changes plugin files without a version bump and a matching entry here.

**Rollback:** find the commit that set a version with `git log --oneline -S'"version": "<X>"' -- <plugin>/.claude-plugin/plugin.json`, then `git revert <sha>` (or `git checkout <sha> -- <plugin>/<file>` for one file), bump the version, add an entry here, and reinstall (`claude plugin marketplace update <m> && claude plugin update <p>@<m>`).

## 0.1.72 (2026-12-28)
- New `head-reviews.sh`, `head-reviews` flow and `new-day` Step 7e: a shared library listed in `discovery.review_repos` is reviewed at its default-branch head even with no PR, and so is each of your open PRs that uses it, each in its own `AUTO-head-reviews` window. A ledger keyed by repo and commit makes it once per commit. A commit counts as reviewed only when its report and checks file exist; a dead window is retried, 3 attempts at most.
- `new-day` Step 3: an item with several open PRs gets one window per PR, keyed `<ITEM>-<repo>`, instead of one worker for all of them.

## 0.1.71 (2026-12-18)
- `new-day`: new "Operator-requested dispatch" section. A hand-requested dispatch first checks the item's blockers and start conditions live, clears what a local window can, and does not spawn while a blocker is open unless the operator says so after seeing the blocker list.

## 0.1.70 (2026-12-18)
- `gate-hook.py`: a `draft`-policy gate can carry an optional `hint`, appended to the deny message. A pack uses it to point the window at its drafting skill instead of the generic "write a draft" line.

## 0.1.69 (2026-12-16)
- `new-day` Step 7: an `inprogress` item that `triage.sh` skips with "state changed since prior dispatch" now gets a worker with `--force`, not a follow-up window. Follow-up windows stay for unchanged skips and resumes. An own open PR is never reported only as "already handled".
- `triage.sh` prints `drop done-no <date>: <reason>` for an `inprogress` item whose latest prior `done.json` has verdict `no`, so such a ticket gets no worker and no follow-up window each day (one report row). `--force` still re-dispatches.

## 0.1.68 (2026-12-15)
- `prs-status`: a new human APPROVED review is its own event. The PR's live window gets `prs-status: APPROVED by <login> on <url>` and only checks what still gates the merge (`mergeStateStatus`, required checks, any ask from the approver); an approval with no live window is logged and spawns nothing. The new-activity prompt now fetches and fast-forwards first and fixes only human threads and conflicts, leaving bot threads and red CI to the pr-watch fixers.

## 0.1.67 (2026-12-15)
- Worker cap: `tmux-dispatch.sh` runs new `slot-wait.sh` in each worker window before bootstrap, so at most `caps.max_workers` (default 4, `AUTO_NEW_DAY_MAX_WORKERS` overrides, 0 = no cap) workers run at once. A window over the cap prints `queued`, waits in its pane, and launches by itself when a busy worker writes done/blocked/failed, exits claude, or passes `SLOT_MAX_AGE_MIN` (120). Ten workers starting together ran titan out of memory and panicked the kernel on 2026-12-15.

## 0.1.66 (2026-12-14)
- `rtm-window.sh`: the "How to run and verify" pager under claude in in-review and follow-up windows drops from 40% to 13% of the window height.

## 0.1.66 (2026-12-14)
- Second guard layer removed: `install-guards.sh` now installs a pass-through `pre-push` hook and `gh` shim (no token, no checklist, no write blocking), and `bootstrap-window.sh` no longer sets the `no-push://` sentinel `remote.origin.pushurl` (it clears a stale one). The PreToolUse gate's two checks are the only outward-action gates. This is what blocked an approved push with "push forbidden in dispatched sessions".

## 0.1.65 (2026-12-14)
- `window-rules.md`: new "Duplicate-work check" (another PR already covering the ticket is the lead item) and "Find facts yourself first" (search chat, PRs, tickets and docs, including threads the operator already started, before any operator task). The "blockers that wait on someone else" rule now searches first. `impl` points at it.

## 0.1.64 (2026-12-14)
- Gate parser: heredoc bodies are stripped before `$(..)` and backtick commands are extracted, so a backticked command name inside heredoc text (a markdown note, a script string) no longer counts as a command.

## 0.1.63 (2026-12-14)
- Cut the PreToolUse gate (`gates.json`, `gate-hook.py pre`) to two checks, both lifted by `approve push`: `gh pr create` in a repo where you have no commits (`glab mr create` always, since GitLab history isn't checked), and `git push` / `gh pr update-branch` onto an open PR that is neither yours nor a bot's. A lookup that fails keeps the gate. Removed: merge, release, post, ticket, chat, admin, `gh pr edit|ready|close`, `gh api` writes, the tmux typing and claude resume guards, and the todo-fallback allowance. Not touched: the per-window git pre-push hook and gh write-shim from `install-guards.sh`.

## 0.1.62 (2026-12-14)
- Dropped the orphaned 0.1.60 own-work pieces: `own_work.py` was never written, so its tests and the `window-rules.md` line saying own work skips `approve push` are gone. Every push and PR write still needs `approve push`.

## 0.1.61 (2026-12-14)
- Removed the gate's self-protection (`self` / `protected_paths`): Bash commands that name `.claude/settings`, `gates.json`, the approvals dir or the guards, and Write/Edit on those files, are no longer denied. It blocked reads like `claude mcp list; grep slack ~/.claude/settings.json`. Push, post, merge, release, ticket, approval tokens and the tmux typing / claude resume guards are unchanged.

## 0.1.60 (2026-12-11)
- Never shipped: `own_work.py`, its gate wiring and the timeout change were not committed; see 0.1.62.
- Push gate, git pre-push guard and gh shim: a push or PR write on the operator's own work needs no `approve push` token or checklist. Own work (`scripts/own_work.py`): the repo's remote already has a commit of theirs (or has no branches yet), and every target branch is new, carries their open PR, or holds only their commits (a default branch only when its last 50 commits are all theirs); for `gh pr edit|ready|close|...` the PR is theirs. Someone else's branch or PR, a repo with none of their commits, tags, `--all`, deletions, `GIT_DIR`, and any failed lookup keep the gate. The denial now says why it isn't own work.
- `gate-hook.py pre` timeout 5s to 30s (the own-work lookups hit the network; the check gives up after 20s and keeps the gate).
- `own_work.py` is protected like the other gate files.

## 0.1.59 (2026-12-11)
- The report skill's `format.md` is the only closing-block spec. `fix-bug`, `impl` and `pr-code-review` end with it: no chat recap, no `## Evidence breakdown` print, no per-PR findings table, no approve tiers (`pr-code-review` maps its rules to `⛔ Request changes`, `💬 Comment`, `✅ Approve`), no final summary block. `window-rules.md`: missing outside work is a `## Your move` item, and a message to send goes to a file in the item folder.
- `inprogress` windows move their own ticket from `Todo` to `In Progress` before the worker starts, so a hand-picked or fallback-promoted ticket no longer stays `Todo` while it's being worked. The gate allows exactly that move: `save_issue` with only `id` and a started state, for `$AUTO_NEW_DAY_TICKET`, when today's dispatch payload for it is in the `inprogress` bucket.

## 0.1.58 (2026-12-11)
- `trust-gate.sh`: a PR that deletes `.claude/` or `.mcp.json` files no longer counts as an agent-config change (a deletion loads nothing), so it neither blocks nor gets the deleted files restored as untracked copies by `neutralize`.
- Dropped the 0.1.57 notes and tests for a PermissionRequest hook that was never applied; `create-work-hooks --auto` removes the `permissions.ask` rules that caused the prompts instead.

## 0.1.57 (2026-12-11)
- Review windows launch when the PR changes `.claude/` or `.mcp.json`: `tmux-dispatch.sh` puts those paths back to the base branch first (`trust-gate.sh neutralize`) instead of blocking. Own-work windows still block.
- Review windows launch when the worktree `.envrc` fails to load (a review needs no credentials). Own-work windows still block.
- Engine Step 1b: run `install-guards.sh` in its own Bash call; bundled with other writes the gate refuses the whole call.

## 0.1.56 (2026-12-10)
- `prs-status-tray`: opening the menu (left or right click) marks every PR seen and turns the bubble gray. "Mark all as seen" is gone.
- New bucket flow skills `/auto-new-day:inreview`, `inprogress`, `inreview-others` and `ready-to-merge`: the entrypoint every sweep window runs. A flow resolves the worker from `bucket_skills[<bucket>]` and runs it with the args unchanged; workers and `bucket_skills` are unchanged.
- In-review and follow-up window rules moved from the `rtm-window.sh` prompt strings into the `inreview` / `inprogress` flows and the shared `references/window-rules.md`; `rtm-window.sh` now launches the flow with `--window`, `--body-file` and `--status-file`.
- The ready-to-merge window runs `/auto-new-day:ready-to-merge <skill>`, which carries the wait-for-approval rules that were an appended system prompt.
- Dispatched worker windows launch `/auto-new-day:<bucket> [--worker <skill>] <worker args>`; `--worker` carries the label-routed pick. Saved plans that name the worker directly still replay.

## 0.1.55 (2026-12-10)
- In-review and follow-up windows: when a blocker waits on someone else, name who to ask and where, with a ready-to-paste message in a senior-engineer tone (`ASK_NOTE` in `rtm-window.sh`).
- `apush` and `apost` approve push and post. `post` now covers only comments, reviews and replies: `gh pr edit|ready|close|reopen|lock|unlock` and `glab mr update|close` moved to `push` (gates and gh shim).
- The self-protection check blocks only writes: reads, `git status|diff|log|show`, redirects to other files and `cp`/`rsync` out of a protected file now pass when a command names a gate file.

## 0.1.54 (2026-12-10)
- Review rules moved from `~/.claude/rules/review.md` to the lazy file `~/.claude/lazy/review.md`; skill references updated.

## 0.1.53 (2026-12-10)
- Closing blocks end with the PR link(s) after `Merge:` (window prompts, dispatch contract, `closing-digest.sh`).

## 0.1.52 (2026-12-10)
- `format` opens the closing-block example in mdp by default; `format pdf` opens only the PDF.

## 0.1.51 (2026-12-10)
- Findings drop the `✓N` verifier count; each carries its evidence level and a `checked:` pointer to what was run or read (pr-code-review, fix-bug, impl, review-isolation).
- Closing blocks are saved and checked by the report skill's global Stop hook (`closing-hook.py`) into `~/reports/<date>/[<status>/]<item>/closing.md`, next to that item's `evidence/`; the plugin's own `stop-closing-block.py` is removed. `closing-digest.sh` reads the new location.

## 0.1.50 (2026-12-10)
- Headless sweep: `run-sweep.sh` runs `claude -p` with turn/budget caps (`caps.sweep_*`), a timeout and an idle watchdog, writes a `warnings:` section and notifies on failure or a missing report, then resumes the session in the same pane, which stays open. Launcher and systemd units call it; `preflight.sh` checks more before claude starts.
- Before claude starts, `run-sweep.sh` runs `state.sh migrate` (idempotent) and the new `legacy-cleanup.sh`, which moves dead legacy state (old per-ticket guards, `guards-reviews/`, top-level `dispatch/`, an empty `sweep.log`, `*.bak` older than 7 days) into `<state_dir>/attic/<date>/`. Never deletes.
- State in code: `state.sh` (per-item set/get/fail/done under flock, schemaVersion 2 with `.items`), `reconcile.sh` (failed.json for lost workers, monthly metrics), `day-status.sh` (`dates/<DATE>-outcomes.md`), `prune-state.sh` (log retention, closed-windows rotation). `state-write.sh`, `mark_done.sh` and `reset-ticket.sh` work on both layouts; a legacy write onto a migrated file is folded into `.items`.
- Triage in scripts: `triage.sh` defers an in-progress item blocked by an unresolved ticket (`--relations`) and ignores stale fallback markers (`--updated-at`); new `rank-reviews.sh`, `pr-union.sh`, `discover.sh`. The new-day skill now calls them, prints the outcomes file on `--show`, and runs reconcile + day-status at the end of the sweep.
- Gates: one declared list in `gates.json`, enforced by the `gate-hook.py` PreToolUse hook in AUTO windows. Approval comes only from the operator typing the action in the window (UserPromptSubmit token, 30 min); `AUTO_NEW_DAY_APPROVED` no longer counts there. New `inbox-hook.py` hands prs-status events to a window when its turn ends.
- Dispatch: `trust-gate.sh` answers the folder-trust dialog only for repos with no `.claude/` or `.mcp.json` changes, `window-watchdog.sh` writes blocked.md for a stalled window, `bootstrap-window.sh` allows a worktree `.envrc` identical to the main one, `tmux-dispatch.sh` adds the profile's `bucket_models` model and skips launch when blocked. `bootstrap-window.sh --item-prefix` and `AUTO_NEW_DAY_ITEM_PREFIX` name the blocked.md stem.
- `rtm-window.sh`: claude panes now start through bootstrap + tmux-dispatch (AUTO env so the gates apply, trust gate, watchdog, `bucket_models` keys `status` / `followup` / `ready-to-merge`), and skip the launch when the item's blocked.md has a reason. The ready-to-merge window waits for a typed approval before any merge, release, push or ticket move.
- Stop hook appends each blocked operator question to the item's blocked.md (also when it lets a second ask through), so the outcomes show a waiting window. SessionStart context is per bucket (`session_context_files_by_bucket`).
- new-day skill: headless-run section, approval-token model instead of the env override, reassign ban scoped to the sweep and its windows acting on their own. fix-bug: unattended runs record questions in blocked.md and continue; no auto-commit unless the caller's contract says commit locally.
- Approvers come from `<state_dir>/approvers.json` when a pre-sweep hook resolved them today, else the profile. The report lists `<state_dir>/needs-creds.json` entries in a `## Needs credentials` table.
- `gc-stale-windows.sh` never touches `AUTO-new-day` / `AUTO-new-day-prev-*`, and keeps a window named by a recent `dispatch/*.loop.json` (a live /loop). `GC_TODAY` overrides today for tests.
- review-isolation section 5: use the domain pack's severe-record script when it has one.

## 0.1.49 (2026-12-10)
- Closing-format review fixes: status/follow-up seeds no longer ask for a second report (decisions go to Calls I made / Your move); dispatched windows start with recaps off so `Merge:` stays the last line; pr-code-review skips its own findings table and Step 9 wrap (and its approve percentage) under dispatch.
- New `stop-closing-block.py` Stop hook saves each window's block to `$D/<KEY>.closing.md` and checks it with the report skill's `check-block.py`; new `closing-digest.sh` shows every window's header, next move and `Merge:` on one screen.
- `Merge:` comes from the report skill's `merge-state.sh`.

## 0.1.48 (2026-12-10)
- Own-work closing blocks drop the ready/not-ready verdict (push state lives in `## Your move` and `Merge:`), and the `Merge:` line is now the last line of every block.
- `format pdf` (or `--pdf`, or asking for a PDF) renders the closing-block example to a PDF and opens it.
- One closing block for every dispatched window: `dispatch-closing.md` section 2 and the `rtm-window.sh` seed now point at the report skill's `format.md` + `format-example.md` instead of restating a shape. `## Decisions made` is now `## Calls I made`.
- `format [less|nvim|pdf]` argument: opens the closing-block example (same viewer as `/report format`) and stops.

## 0.1.47 (2026-12-10)
- Step 3 finds every linked PR: the PR set is resolved live each sweep (never reused from `state.json`) and unioned with the new `scripts/linked-prs.sh <ITEM>`, which lists your open PRs naming the item key in title or branch. A companion PR opened after the last sweep was being missed.

## 0.1.46 (2026-12-09)
- review-isolation: generic wording for the dev-env lazy file (domain-neutral check passes).

## 0.1.45 (2026-12-09)
- `dispatch-done.sh write --started-at <iso>` records `startedAt`, so a later recheck can use the run's start as its cutoff.
- dispatch-resume: the snippet reads the sweep's `AUTO_NEW_DAY_FORCE`, skips the fast-path for `--recheck` in the same Step 0, and passes `STARTED_AT` to the manifest write.
- dispatch-closing: drop the false "symlinked" claim; domain packs may keep their own copy.

## 0.1.44 (2026-12-09)
- review-isolation: reviewers and validators get an operational kit (env/credential recipe paths, login flows, tenant hosts, run commands, log tool) but still no implementation context. Test: does the line change what the agent concludes? Then leave it out.

## 0.1.43 (2026-12-05)
- `pr-age-tag.sh`: AUTO-* windows named `<...>#<pr>` get a `@pr-age` tag (15, 20, 25...) once their PR is open over 15 days. The sweep, `rtm-window.sh` and `tmux-dispatch.sh` run it.
- `prs-status-tray`: the bubble turns green only when a PR has a comment you haven't opened. Opening a PR row marks it seen, and a "Mark all as seen" item clears them all.
- `new-day`: a same-day re-run also restores missing in-review and follow-up windows, without re-spawning workers that already have a `done.json`.

## 0.1.42 (2026-12-01)
- Reviewers ask the redundancy question: does a new retry/backoff, cache, limiter, or lock duplicate a pinned dependency (review-isolation.md section 1). fix-bug plan review R6 treats a ticket-prescribed mechanism as a hypothesis.

## 0.1.41 (2026-12-01)
- Where it stands moves off the status page: the in-review and follow-up windows' claude ends its report with the ✅/⛔ merge line and a Blocked | Unblock table.

## 0.1.40 (2026-12-01)
- `# Where it stands` cells stay under ~30 characters: a wider row wrapped mid-table in a narrow nvim pane.

## 0.1.39 (2026-12-01)
- `# Where it stands`: a ✅/⛔ Can merge line above a Blocked | Unblock table.

## 0.1.38 (2026-12-01)
- `# Where it stands` table: Blocked, Unblock, Can merge are the header row, one data row under them.

## 0.1.37 (2026-12-01)
- `# Where it stands` is a three-row table (Blocked, Unblock, Can merge), not lines.

## 0.1.36 (2026-12-01)
- Status window pages open with a three-line `# Where it stands`: Blocked, Unblock (action + owner), Can merge. The window's claude keeps it current.

## 0.1.35 (2026-12-01)
- Status windows: the status table and `Recommended:` line are off the page. They move to a `<item>.status.md` sidecar the window's claude (and the repeat follow-up check) reads; the page is only run-and-verify, `---`, then the ticket.

## 0.1.34 (2026-12-01)
- In-review and follow-up status windows: the page is now the body file itself, shaped as a run-and-verify section, a `## Status` part, then `---` and the ticket title + full description. It opens in nvim (auto-reloads) when present, `less` otherwise, and the window's claude keeps the run-and-verify section current.

## 0.1.33 (2026-12-01)
- In-review window reports open with a `Blocking:` line and a `Replies owed:` line (every human reviewer, not just the approver), and the thread table names the reviewer.
- In-review window reports are now a fixed set of short tables (status, threads, commits, outside-work decisions) with a one or two sentence TLDR and a numbered `Left for me` list; empty sections are left out.
- The sweep's Step 6 morning report is one short table per section (`item | PR | state | next step | window`), post-merge failures included.
- The Step 7 in-review description now matches 0.1.31: windows draft thread replies only, never the comment that moves the PR forward.
- In-review windows re-pull live state with `show-comments` before answering any later question about comments, approvals or merge readiness. A review submitted after the window started was missed when the window answered from its opening snapshot.

## 0.1.32 (2026-11-29)
- `fix-bug` defer policy now carries the operator-decision rule for work in another repo or a follow-up ticket, which 0.1.31 described but didn't ship.

## 0.1.31 (2026-11-24)
- In-review windows no longer draft a top-level re-review ping or a recap of what changed, only thread replies that need a real answer. The in-review body's `Recommended:` line no longer suggests pinging reviewers. The weekly-report step uses a generic ticket-id placeholder.
- In-review window reports open with a no-context TLDR of what the PR does and what is about to be pushed, and leave out the outside-work section when nothing outside the repo is needed.
- Whether missing work in another repo or a follow-up ticket must land before merge is now always shown as an operator decision (in-review and follow-up windows, `fix-bug` defer policy), never settled by the agent.

## 0.1.30 (2026-11-23)
- In-review status windows now work the PR instead of only summarizing: check each open thread against the code, fix and commit gaps locally, flag stale blockers, and draft (never post) the next comment.
- A PR whose `reviewDecision` is still `CHANGES_REQUESTED` counts as actionable regardless of age.
- In-review and follow-up windows pull live PR state and check PR age: open more than 7 days flags possible missing work outside the repo (body files get an `Open for` row, the report a warning).
- `rtm-window.sh` / `refresh-decision.sh` target tmux sessions by exact name, so `AUTO-inreview` windows no longer land in `AUTO-inreview-others` when `AUTO-inreview` does not exist yet.

## 0.1.29 (2026-11-13)
- `prs-status` (GitLab): skip service accounts as well as bots when picking the last commenter.

## 0.1.28 (2026-11-13)
- `prs-status`: `PRS_STATUS_FORGE=gitlab` lists your open GitLab MRs through `glab` (last human commenter, conflicts; no CI); `GH_HOST` points the GitHub path at another host; log timestamps no longer need GNU `date -Is`.
- `prs-status-tray`: toggle / check-now drive a launchd agent (`com.kanon.prs-status`) on macOS.

## 0.1.27 (2026-11-13)
- `prs-status-tray`: `PRS_STATUS_SSH="ssh ... user@host"` shows and controls another machine's prs-status timer (one shell snippet runs locally or over SSH); opens URLs and notifications with the macOS equivalents on Darwin.

## 0.1.26 (2026-11-13)
- Window names carry the PR number: own-work / followup windows are `<ITEM>-<repo>#<pr>` (no `#<pr>` until a PR exists), teammate reviews are `<repo>#<pr>`. `prs-status` opens new windows with the same name.

## 0.1.25 (2026-11-13)
- New `scripts/prs-status-tray` (pystray): a speech-bubble tray icon, green while `prs-status.timer` is on and grey when off. Its menu turns the timer on/off, runs a check now, opens the log, and lists each open PR with who commented last (click opens the PR). `--install` links it into `~/.local/bin`.
- `prs-status` stores `lastHumanBy` per PR; a plain `prs-status` run (no flags) is now read-only, so a manual check can't swallow events before the timer routes them.

## 0.1.24 (2026-11-13)
- New `scripts/prs-status`: every 15 min (`prs-status.timer`, weekdays 06:00 to 21:00 in the profile `tz`) it snapshots your open PRs and routes new human comments/reviews, CI turning red, or a new conflict. The live claude window already on that PR gets a message (checked that it went busy); otherwise a new `AUTO-inreview` window runs `bucket_skills.inreview --recheck`. A failed dispatch is retried next tick.
- `launch-auto-new-day.sh --install` also installs and enables `prs-status.timer` and links `~/.local/bin/prs-status`.
- `new-day` Step 8 runs `prs-status --baseline` so the timer only reacts to activity after the sweep.
- `gh api` list calls for PR comments / reviews / commits now page through everything (`--paginate --slurp` + `jq add`). GitHub pages at 30, so a busy PR silently dropped its newest reviews; `pr-code-review` reads the head SHA from `gh pr view --json headRefOid` instead of `commits[-1]`.

## 0.1.23 (2026-11-12)
- Removed employer and work-pack references from comments, docs, and examples across scripts, skills, and references (ticket IDs, repo and vendor names, logins, wrapper skill names, `~/work` paths); the code is unchanged.
- `check-domain-neutral.sh` denylist also catches wrapper skill names, more ticket prefixes, SDK type names, and reviewer logins.
- `pr-code-review`: the log-root step resolved scripts from a path that no longer exists; it now uses `${AUTO_NEW_DAY_SCRIPTS_DIR:-${CLAUDE_PLUGIN_ROOT}/scripts}`.

## 0.1.22 (2026-11-12)
- Stop hook: recognize slash-command prompts stored as `<command-name>` tags and skip meta entries, so the check fires on dispatched runs.

## 0.1.21 (2026-11-12)
- Push gate: inside a dispatched window, `AUTO_NEW_DAY_APPROVED=1` no longer lifts `git push` / `gh pr create` alone; the guard needs `$AUTO_NEW_DAY_DATE_DIR/dispatch/<TICKET>.checklist.json` for the exact commit with every item passing (or `operator_approved`). Contract in `scripts/install-guards.sh`.
- New plugin hooks (`hooks/hooks.json`), dispatched windows only: Stop hook blocks a turn that ends by asking the operator to decide; SessionStart hook injects the profile's `session_context_files`, split into chunks under the hook-output cap.
- `new-day` documents both.

## 0.1.20 (2026-11-12)
- `decide-dont-punt.md`: evidence level instead of a percentage; settled forks go in the closing report's `## Decisions made` table.

## 0.1.19 (2026-11-12)
- `pr-code-review`: split verifier results keep a finding only when a confirming verifier reached `reproduced`/`cited` (replaces `NUANCED<60%`).

## 0.1.18 (2026-11-12)
- `pr-code-review`: rule-based approve verdict (first matching rule wins) replaces the `approve_pct` score.

## 0.1.17 (2026-11-12)
- Findings carry an evidence level and `✓N` from `~/.claude/rules/review.md` instead of a confidence percentage; `fix-bug` reports evidence per symptom.

Earlier versions: `git log -- general/marketplaces/auto-new-day`.
