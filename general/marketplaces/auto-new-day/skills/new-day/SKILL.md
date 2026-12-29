---
name: new-day
description: Morning triage engine. Discovers the work assigned to you on GitHub (issues + PRs across a configured repo list), classifies each item into four buckets, and fans the actionable ones out to tmux windows where a child claude does the work, commits locally, and NEVER pushes or opens a PR. You read the results later. Buckets, approvers, repos, and the dispatched skill all come from a dispatch profile (no domain knowledge is hardcoded). Triggers on "/auto-new-day", "run my morning triage", "check my in-review PRs", "check my assigned issues", "any new comments on my PRs", "did anyone approve my PRs", "do my morning reviews". Do NOT trigger for a single named PR (use a direct review), or to pick from a team backlog. This is the generic engine; a domain pack (e.g. a private pack layered on top) can supply its own profile + skills on top.
argument-hint: '[format [pdf|nvim|less] | <date> | --date <date> | --resume | --show [<date>] | --reset <ITEM> | --dry-run | --force | --fast]'
---

# auto-new-day (engine)

Triage your open GitHub work in one unattended pass and dispatch the actionable items to tmux windows. This is the domain-neutral engine: everything specific to a person or project comes from a **dispatch profile**, and the ticket source is GitHub (`gh`), not any one tracker.

## Project memory (in force for the engine AND every dispatched child)

This skill runs from a plugin cache dir, so state it plainly: the engine and every child it spawns operate under the operator's memory files, and MUST consult them:

- `$HOME/CLAUDE.md` (global) plus the nearest ancestor project `CLAUDE.md` / `CLAUDE.local.md` walking up from the working dir. Read them before classifying or dispatching.
- Their `.claude/lazy/*.md` indices (`$HOME/CLAUDE.md` → `~/.claude/lazy/`; a project file → its sibling `.claude/lazy/`). Load a lazy file when its **Read when** trigger matches the current step; don't bulk-load. Each dispatched child inherits this via its cwd (the repo under `working_root`), so it picks up the project `CLAUDE.md` automatically, and the worker skill loads the triggered lazy files.

## Profile resolution (do this first)

Load the active profile once, at the top, before anything else:

1. `$AUTO_NEW_DAY_PROFILE` if set (a path to a profile JSON).
2. else `~/.config/auto-new-day/profile.json` if it exists (a domain pack's `setup` writes this).
3. else `${CLAUDE_PLUGIN_ROOT}/profiles/default.json` (the built-in GitHub profile).

Profile fields:

- `working_root` — dir where repo checkouts live (branches get checked out here). `~/src`, etc.
- `state_dir` — where sweep state lives (`state.json`, `dates/`, `done/`, `markers/`, `guards/`, `weekly/`). Exported as `AUTO_NEW_DAY_STATE_DIR`; env wins, else this, else `~/.local/state/auto-new-day`. Set it to an existing state dir (e.g. `<state_dir>`) to reuse prior dedupe/resume history. A leading `~` is expanded.
- `tz` — IANA timezone for the weekly-report day + the systemd timer's `OnCalendar` (empty = system local time). Read by `launch --install` and `weekly-report.sh`.
- `gh_account` — the `gh` auth account to use (`gh auth switch -u <acct>`), or null for the current one.
- `ticket_source` — `"github"` for this engine. (`"linear"` is reserved for a domain pack that overrides discovery.)
- `discovery` — `{ assignee, repos[], issue_states[], pr_states[], max_pr_age_days? }`. `repos` is the list of `OWNER/REPO` (or globs under `working_root`) the sweep scans. `assignee` is usually `@me`. `max_pr_age_days` (optional, 0/absent = no cap) drops teammate-review (`inreview-others`) PRs opened more than that many days ago, UNLESS you engaged with the PR before it crossed that age (see `triage.sh` `pr-too-old`).
- `discovery.review_repos` (optional): shared libraries to review once per commit even without a PR, plus your open PRs that use them. `[{repo, dependents: [{repo, file, contains}]}]`; a dependent PR counts when `file` at its head contains `contains`. Needs `bucket_skills["head-reviews"]`. See Step 7e.
- `buckets` — prose classification rules for `inreview` / `inprogress` / `inreview-others` / `ready-to-merge`. The engine reads these as the definition of each bucket.
- `bucket_skills` — `{ bucket -> slash-command }` naming the worker skill per bucket. The engine never launches a worker directly: each window runs the bucket's flow (`/auto-new-day:<bucket>`), which resolves and invokes this worker (see "Dispatched skills"). Default: `/auto-new-day:impl` for all dispatched buckets. `ready-to-merge` has none by default (plain shell / auto-merge); set `bucket_skills["ready-to-merge"]` to a skill (e.g. `/my-prs`) to instead open ONE claude session running that skill for all approved PRs (skill mode, Step 7d). A value may also be a label-routing map (see "bucket_skills map form" under the Linear backend).
- `review_chain` — extra skills a review window runs before the main review skill (generic `[]`).
- `approvers` — GitHub logins whose APPROVED review moves a PR to `ready-to-merge` and clears it from the teammate-review candidate set. `$STATE_DIR/approvers.json` (`{approvers, source, team, resolvedAt}`, written by a pre-sweep hook) overrides it when `resolvedAt` is today; everywhere below, `approvers[]` means that resolved list.
- `caps` — `{ review_prs_per_sweep }` (default 5), `max_workers` (most worker windows busy at once, default 4, 0 = no cap; `AUTO_NEW_DAY_MAX_WORKERS` overrides, read by `tmux-dispatch.sh`) plus the headless sweep's `sweep_max_turns`, `sweep_max_budget_usd`, `sweep_timeout_min`, `sweep_idle_min` (read by `run-sweep.sh`).
- `priority_repos` — repos whose review requests rank first in `rank-reviews.sh`.
- `bucket_models` — optional `{ bucket -> model }` for window claude sessions (`tmux-dispatch.sh` uses the session's bucket; `rtm-window.sh` uses `status`, `followup`, `ready-to-merge`).
- `session_context_files` / `session_context_files_by_bucket` — files the SessionStart hook injects into dispatched windows, per bucket when the map is present.
- `guards` — `{ push, pr_create, pr_comment, merge }`, all `"blocked"` by default. Drives which guard machinery each bucket gets. `merge` also accepts `"auto-on-clean-approval"`: Step 7d then auto-merges an approved PR that passes the clean-approval check instead of parking a shell (see Step 7d). Absent or `"blocked"` keeps the never-merge default.
- `followup_change_categories` — optional list of domain-specific change categories the followup body checks first (e.g. "New resource types"). Absent = only the generic categories.

Resolve paths + export the profile values the helper scripts read, once at the top:

```bash
export AUTO_NEW_DAY_SCRIPTS_DIR="${CLAUDE_PLUGIN_ROOT}/scripts"
export AUTO_NEW_DAY_STATE_DIR="${AUTO_NEW_DAY_STATE_DIR:-<profile.state_dir, ~-expanded, else $HOME/.local/state/auto-new-day>}"
# from the resolved profile JSON:
export AUTO_NEW_DAY_WORKING_ROOT="<profile.working_root>"
# a pre-sweep hook may resolve approvers fresh: use them when written today
if jq -e --arg d "$(date +%F)" '(.resolvedAt // "") | startswith($d)' "$AUTO_NEW_DAY_STATE_DIR/approvers.json" >/dev/null 2>&1; then
  export AUTO_NEW_DAY_APPROVERS="$(jq -r '.approvers | join(" ")' "$AUTO_NEW_DAY_STATE_DIR/approvers.json")"
else
  export AUTO_NEW_DAY_APPROVERS="<profile.approvers, space-joined>"        # e.g. "alice bob carol"
fi
export AUTO_NEW_DAY_APPROVERS_NAME_RE="<profile.approvers_name_re or empty>"
export AUTO_NEW_DAY_MAX_PR_AGE_DAYS="<profile.discovery.max_pr_age_days or 0>"  # 0 = no age cap
export AUTO_NEW_DAY_POST_MERGE_DAYS="<profile.discovery.post_merge_days or 3>"  # Step 4b window
SCRIPTS="$AUTO_NEW_DAY_SCRIPTS_DIR"
STATE_DIR="$AUTO_NEW_DAY_STATE_DIR"
[ -n "<profile.gh_account>" ] && gh auth switch -u "<profile.gh_account>"
```

Every `dates/`, `done/`, `markers/`, `guards/`, `weekly/`, and `state.json` path derives from `$STATE_DIR`. `triage.sh`, `reset-ticket.sh`, and `snapshot-inrepo.sh` read `AUTO_NEW_DAY_WORKING_ROOT` + `AUTO_NEW_DAY_APPROVERS` (`triage.sh` also reads `AUTO_NEW_DAY_MAX_PR_AGE_DAYS`); the launcher reads `AUTO_NEW_DAY_SLASH` / `AUTO_NEW_DAY_TZ`.

## Headless run

The timer runs the sweep headless: `scripts/run-sweep.sh` calls `claude -p` with turn and budget caps (`caps.sweep_max_turns`, `caps.sweep_max_budget_usd`), a timeout and an idle watchdog, then resumes the session interactively in the same pane. Before claude starts it already ran preflight, `state.sh migrate`, `legacy-cleanup.sh`, `prune-state.sh` and the pre-sweep hooks; do not repeat them. Two musts: write `dates/<DATE>-report.md` before you finish (run-sweep reports a missing file as a failed sweep), and make your final message the Step 6 report. If turns or budget run low, skip the remaining dispatches and write the report, listing what was skipped under `warnings:`.

## CRITICAL: the sweep itself NEVER blocks on a question

The sweep runs unattended on a morning timer. NEVER call `AskUserQuestion` or any interactive prompt anywhere in the sweep. When a judgment call comes up (stale marker vs new feedback, dirty checkout, resume-vs-fresh), make the best defensible guess, act, and record it in the Step 6 report with a `⚠️` so the operator can override after the fact. "When in doubt, best-guess and flag it" is the rule; "when in doubt, ask" is forbidden. This binds even when run by hand.

## CRITICAL: the sweep NEVER (re)assigns; Todo → In-Progress only via profile opt-in

The reassign ban is absolute. Promoting `Todo` is forbidden by default and is lifted ONLY by an explicit profile opt-in (`discovery.todo_fallback`), under tight limits.

FORBIDDEN, no exceptions, no profile flag, no domain-pack override:

- **NEVER assign or reassign a ticket** to the operator or anyone else. The operator owns their own assignments; the sweep only ever reads `assignee`. No flag lifts this.
- **NEVER change status by default.** With no `todo_fallback` opt-in, NEVER promote a `Todo` / `Backlog` / any non-started ticket into a started status. No backlog-fill, no "keep the sweep busy" promotion. An empty in-progress bucket dispatches nothing.

**Single exception — `discovery.todo_fallback` (opt-in, Linear backend only).** When the active profile sets `discovery.todo_fallback: "top-one"` AND the In-Progress bucket is genuinely empty after discovery, the sweep MAY promote exactly ONE `Todo` ticket already assigned to the operator into `In Progress` and dispatch it (see Step 2b). Every limit is mandatory: (a) In-Progress must be empty, never alongside existing in-progress work; (b) exactly one ticket, the highest-priority `Todo` that is NOT blocked by an unmerged ticket (a `blockedBy` relation pointing at a ticket that is not yet Done/merged disqualifies it), tie-break most-recently-updated `updatedAt`; (c) `Todo` only, never `Backlog` / `Triage` / any other status; (d) already assigned to the operator, the reassign ban above still holds and the sweep never sets `assignee`; (e) team-scoped to `discovery.team`. Absent the flag, the default (dispatch nothing) holds for every backend.

Scope: these bans bind the sweep and every window it dispatches, acting on their own. A command the operator types in a window (for example `merge it` in the ready-to-merge window, whose skill may then move or reassign the ticket as part of its merge handoff) is the operator acting, not the sweep; the gate hook still holds it until that typed approval.

The sweep discovers work already assigned to the operator; it never assigns. Aside from the `todo_fallback` promotion above (one `save_issue` status change, within limits (a)-(e)) and an `inprogress` window moving its own still-`Todo` ticket to `In Progress` (see `skills/inprogress/SKILL.md`; the gate allows that one move for `$AUTO_NEW_DAY_TICKET` only), the only ticket-tracker writes the sweep makes are `list_diffs`/`list_comments` reads plus the Step 7d approved-PR archive bookkeeping in the sweep's own `state.json`/`done/` (never the tracker). Any OTHER `save_issue` / status-change / assignee-change call anywhere in the sweep is a bug.

## CRITICAL: local-only contract (binds every dispatched child)

Enforced by BOTH prompt text AND mechanical guards set up in the window bootstrap.

1. **NEVER push.** No `git push` in any form. Commits stay local until the operator pushes.
2. **NEVER create a PR.** No `gh pr create`.
3. **NEVER ask the operator mid-flight.** A blocked child writes one line to `$STATE_DIR/dates/<DATE>/dispatch/<ITEM>.blocked.md`, finishes what it safely can, and exits.
4. **PR comments/reviews are bucket-dependent.** Own-work buckets (`inreview`, `inprogress`) hard-block `gh pr comment` / `gh pr review` / write `gh api`. The teammate-review bucket (`inreview-others`) leaves the token reachable but the review skill never posts (contract, not shim).

Mechanical guards (installed before the child starts, via `install-guards.sh`):

- `core.hooksPath` points at a per-profile hooks dir whose `pre-push` and the optional `gh` shim are pass-throughs. The real gates are the PreToolUse gate (`gates.json` + `scripts/gate-hook.py`): `gh pr create` in a repo where the operator has no commits, and a push onto an open PR that is neither theirs nor a bot's. When the operator types `push it`, `apush` or `approve push` in that window, a UserPromptSubmit hook writes a 30-minute token for that session. Nothing the model does counts: no env var, no file write.
- Review windows launch when the PR changes `.claude/` or `.mcp.json`: `tmux-dispatch.sh` first puts those paths back to the base branch (`trust-gate.sh neutralize`). A `.envrc` that fails to load is skipped for them too. Own-work windows still block on both.
- Plugin hooks (`hooks/hooks.json`), dispatched windows only: a Stop hook blocks a turn that ends by asking the operator to decide while the turn came from a slash-command prompt, and appends the question to `<ITEM>.blocked.md` so it shows in the outcomes; a SessionStart hook injects the profile's `session_context_files_by_bucket[$AUTO_NEW_DAY_BUCKET]` (or the flat `session_context_files` when the profile has no per-bucket map), split into chunks under the hook-output size cap.

These catch an honest-but-forgetful child, not an adversarial one (inline `--no-verify`, absolute `/usr/bin/gh`, etc. are known, accepted escape hatches). The contract is defence-in-depth, not a sandbox.

## Dispatched skills

Every dispatched window runs its bucket's **flow** skill, `/auto-new-day:<bucket>` (`inreview`, `inprogress`, `inreview-others`, `head-reviews`, `ready-to-merge`). The flow is the entrypoint; it wraps the worker:

- **Worker mode** (sweep-dispatched worker windows): the flow resolves the worker from `bucket_skills[<bucket>]` (same profile resolution as above; `--worker <slash>` in its args wins) and invokes it with the remaining args unchanged. It adds nothing that changes the worker's behavior. Shared text: `references/flow-worker.md`.
- **Review-window mode** (`--body-file` given, `rtm-window.sh` in-review and follow-up windows): the `inreview` / `inprogress` flow holds the window rules (`references/window-rules.md`) plus its own steps. `inreview-others` has only worker mode. `ready-to-merge` sets the wait-for-approval rules, then runs the bucket's skill.

`bucket_skills` still names the workers. The generic default is `/auto-new-day:impl` for `inreview` / `inprogress` / `inreview-others`. A domain pack overrides these (e.g. a connector pack maps `inprogress` bug-labeled items to its own bug skill). `ready-to-merge` runs no child by default (the operator's own parked shell / the auto-merge path); when `bucket_skills["ready-to-merge"]` is set it opens ONE claude session running that skill (Step 7d skill mode).

## Modes (parse once, at the top)

Alongside profile + path resolution, parse the argument tail once and cache booleans:

- `format [pdf|nvim|less]`: show the closing-block format every dispatched window prints, then stop. Run `"$HOME/.claude/skills/report/scripts/show-format.sh" [pdf|nvim|less]` (same viewer as `/report format`: mdp by default; `pdf` / `--pdf` or a PDF request opens the PDF only, no mdp; `nvim`/`less` show the raw example in a pane). No profile, no discovery, no state. Check this before anything else, including profile resolution.

- `--dry-run` / `-n` (or `AUTO_NEW_DAY_DRY_RUN=1`): discovery runs (read-only), the per-day create.md is written with a `-dryrun` infix, but NO tmux spawn, NO side-effect files, NO state writes. Safe to repeat.
- `--force` / `-f`: bypass the marker dedupe check so items re-dispatch even if a marker says they were handled. In-review items a prior sweep already worked are forwarded to the child as `--recheck` (light pass on new feedback only); every other item gets `--force` (full redo, resume fast-path bypassed).
- `--fast`: children run their normal parallel-subagent fan-outs. Default (no `--fast`) injects `--no-subagents` + `NO_SUBAGENTS=1` so unattended runs cost one pass of tokens, not N.
- `--date <date>` or a bare date phrase (`today`, `yesterday`, `june 16`, `2026-06-16`): replay a saved day's plan from `dates/<DATE>-create.md`, re-spawning any windows not already running. No discovery, no `gh`. Resolve with `${SCRIPTS}/resolve-date.sh`.
- `--resume`: restore-after-reboot shortcut. Resolve the newest saved plan with `${SCRIPTS}/resolve-resume-date.sh` (it prints the latest `dates/<DATE>-create.md` date, ignoring dry-run copies), then run the `--date <that>` replay path exactly. Use it when a reboot killed the tmux sessions and you don't want to look up which day the last sweep was. If the helper exits non-zero (no saved plan), print its one-line message and stop; no discovery. Only the dispatched worker windows come back this way (they live in create.md); `AUTO-followup` / `AUTO-ready-to-merge` windows are rebuilt by the next real sweep, not by resume.
- `--show [<date>]`: print that day's persisted report, then refresh and print the outcomes table: `${SCRIPTS}/day-status.sh --date-dir "$STATE_DIR/dates/<DATE>"` writes `dates/<DATE>-outcomes.md` (done / blocked / failed / in-flight / stalled / lost / status per item); `cat` it. That file is the only write. No spawn, no other state writes.
- `--reset <ITEM>`: shell out to `${SCRIPTS}/reset-ticket.sh <ITEM>` to wipe every dedupe artifact for one item, then exit (no sweep).

Mutual exclusion: `--date` / `--resume` / `--show` / `--reset` are mutually exclusive with each other; `--dry-run` and `--force` compose with `--date` / `--resume`. Bail with a one-line `ERROR:` on an illegal combination.

## Preconditions

- `gh` authenticated (as `gh_account` if the profile names one; `gh auth switch -u <acct>` if needed).
- `jq` and `tmux` on `$PATH`.

Bail with a clear one-line error if any fails.

## Error-handling contract

The sweep fires headless; a single `gh` blip must not crash it. Every `gh` call in discovery (Steps 2-4) is wrapped log-and-continue: on failure, append one line to `$STATE_DIR/sweep.log`, record the skip, and move to the next item. EXCEPTION: the FIRST call (identity + the initial `gh issue list`) is terminal, bail with `ERROR:` + exit 1 (if GitHub is fully down, fail loud, do not write a green report). Skipped items are tagged `(data partial: <reason>)` in the report and do NOT advance their `lastCheckedAt`.

## Step 0.5. Idempotent re-run (fast-path)

If a sweep already ran today (`dates/<TODAY>-create.md` exists AND `state.json.lastSweepAt` is today), or an explicit `--date` was given, do NOT redo discovery. Parse the per-day create.md and re-spawn any windows missing from their tmux session via `${SCRIPTS}/tmux-dispatch.sh`. No `gh`, no state writes. This is the same machinery date-replay uses; see the create.md format below (`## AUTO-<rank>-<bucket>` → `### Window: <name>` → a `#### bootstrap` block + a `#### claude invocation` line).

A same-day re-run (not `--date` / `--resume`) also restores the windows create.md does not hold, so every own open PR still has a window (Step 7 item 1):
- A worker whose item already has `dispatch/<ITEM>.done.json` is NOT re-spawned (that would redo finished work). Open an in-review status window for it instead.
- Re-list the operator's own In-Review tickets live from the ticket source, one read query, so a ticket that reached In Review after the morning sweep is included. Every one with no window in `AUTO-inreview` gets a status window via `rtm-window.sh --status inreview`. Reuse today's `inreview-<ITEM>.body.md` when it exists. Otherwise write one in the Step 7 page shape.
- Re-open each `AUTO-followup` window from today's `followup-<ITEM>.body.md` that is missing.
- List each restored window in the report. A worker it skipped because of `done.json` gets a row too.

## Step 0.7. Pre-sweep cleanup

`${SCRIPTS}/gc-stale-windows.sh` closes every `AUTO-*` window created before today, so the sweep never stacks more than one day of windows. Before killing each one, it appends the window plus every Claude conversation in it (session id, cwd, transcript path, `claude --resume` command) to `$STATE_DIR/closed-windows.md`. It keeps a window whose Claude is still busy, and the sweep's own session (best-effort, always exits 0). Mention the closed count and the log path in the Step 6 report's `warnings:` block.

## Step 1. Resolve identities

- **You:** the `gh` account (`gh api user --jq .login`), matched against `discovery.assignee` when it is `@me`.
- **Approvers:** `approvers[]` from the profile. An APPROVED review from any of these logins clears a PR (moves it to `ready-to-merge`, removes it from the teammate-review set). Cache matched logins in memory to short-circuit later PRs.

## Step 1b/1c. Checkpoint + history

`mkdir -p $STATE_DIR/dates/<TARGET_DATE>/{dispatch,markers}`. Write the dispatch plan to `dates/<TARGET_DATE>-create.md` BEFORE creating any tmux session, so a session never exists empty. Install the shared guards once per profile:

```bash
"$SCRIPTS/install-guards.sh" "$STATE_DIR/guards/own-work" --with-gh-shim
"$SCRIPTS/install-guards.sh" "$STATE_DIR/guards/review"
```

Snapshot prior in-repo artifacts with `${SCRIPTS}/snapshot-inrepo.sh --to "$DATE_DIR"` (best-effort). Skipped in dry-run.

## Step 2. Discover your assigned work (GitHub)

Start with `${SCRIPTS}/discover.sh --date-dir "$DATE_DIR" [--owner <org>]... --details` (also in dry-run; it only reads). It writes `discovery/me.json`, `my-prs.json`, `review-requested.json`, `pr/<owner>-<repo>-<n>.json` and `errors.log` under the date dir. Read those files instead of composing the same `gh` calls; its exit 3 (identity call failed) is the terminal first-call failure from the error contract. With the Linear backend, also dump each MCP list result you use to `$DATE_DIR/discovery/linear/<name>.json`, so the scripts below read files, not chat.

Over `discovery.repos` (or every repo matched under `working_root`):

- **Assigned issues** (drive `inprogress`): `gh issue list --repo <r> --assignee "<assignee>" --state <issue_states> --json number,title,url,labels,updatedAt`.
- **Your open PRs** (drive `inreview` / `ready-to-merge`): `gh pr list --repo <r> --author "@me" --state <pr_states> --json number,title,url,headRefName,updatedAt,reviewDecision,labels`, or `gh search prs --author @me --state open` across repos in one call.

Tag each with its source. A PR you authored is a candidate for `inreview` / `ready-to-merge`. To decide whether an assigned issue already has a PR, resolve its linked PR via GraphQL `issue.closedByPullRequestsReferences` (fallback: `gh pr list --search "<issue-url> in:body"`): no linked PR means `inprogress` unstarted; a linked PR authored by someone else means `inprogress` unverified. This linkage is best-effort, GitHub only links PRs that close or reference the issue, so a related-but-unlinked PR can misclassify as unstarted; flag it in the report.

On the GitHub backend there is no "promote a Todo into In Progress" fallback: a genuinely empty morning simply dispatches nothing to `inprogress` (GitHub issues have no started/unstarted status model to promote through). The `discovery.todo_fallback` opt-in is a Linear-backend feature only (Step 2b); on any backend, moving a ticket without that opt-in, or assigning it to the operator ever, is forbidden (see "CRITICAL: the sweep NEVER (re)assigns; Todo → In-Progress only via profile opt-in").

## Step 2c. Teammate PRs needing your review (`inreview-others`)

`gh search prs --review-requested @me --state open` (or per-repo `gh pr list --search "review-requested:@me"`). For each: skip if already approved by an `approvers[]` login; skip self-authored; skip if you already engaged (submitted a review / comment / inline reply) AND nothing newer has landed since (compute `myLatestActivityAt` from `gh pr view --json reviews,comments` + inline `gh api .../comments`, compare against the latest commit + others' comments). Then rank and cap with a script, not by hand: write the survivors as a JSON array of `{url, repo, createdAt, updatedAt, reRequested, mentioned, reviewedByMe}` and run `${SCRIPTS}/rank-reviews.sh --profile <profile> <file>`. It orders by `priority_repos`, re-request or mention, age, then recency, keeps one slot for the oldest unreviewed PR, and caps at `caps.review_prs_per_sweep`. Dispatch `.selected`; list `.backlog` in the report as one line each with its `why`.

## Step 3. Resolve PR state for each own item

Run this for EVERY open PR linked to the item, not just the newest one: a ticket often has a companion PR in another repo (a config, fixture, or registry PR) whose state matters as much as the main one. Each open PR is classified on its own signals and gets its own window. When the item has two or more open PRs, use `<ITEM>-<repo>` as that PR's key everywhere a per-window key goes (`triage.sh --key`, marker, `bootstrap-window.sh --ticket`, payload and body file names, `state.sh set` for its marker and snapshot), so their done files never overwrite each other. Two PRs of one item in the same repo use `<ITEM>-<repo>-<pr>`. An item with one open PR keeps the bare `<ITEM>` key. The payload names the window's PR as `prUrl` and its siblings as `extraPrUrls`, for context only: a worker edits its own PR's branch. The `<ITEM>` entry in `state.json` still lists the full PR set.

**Resolve the PR set live on every sweep, for every own item, then union it with `${SCRIPTS}/linked-prs.sh <ITEM>`.** Never take it from `state.json` `prUrl`/`extraPrUrls`, a prior create.md, or a prior report: a companion PR opened after the last sweep is missing from all of them. `linked-prs.sh` lists your open PRs, across every repo, whose title or branch names the item key, which also catches PRs the ticket source never linked. A PR that either source finds counts. Then run `${SCRIPTS}/pr-union.sh --search "$DATE_DIR/discovery/my-prs.json" --known <urls.json> --state "$STATE_DIR/state.json"` (`<urls.json>` = the ticket-source and `linked-prs.sh` URLs as a JSON array): every known URL the search missed is checked live with `gh pr view`, so search-index lag never reads as "no PR". Use its `.prs`; report `.recovered` and `.unresolved` under `warnings:`, and treat `.closed` as closed or merged. Every PR in the set gets its own row in the Step 6 report, and the full set goes back into `state.json`.

`gh pr view <url> --json reviews,author,number,headRefName,headRefOid,baseRefName,updatedAt,statusCheckRollup`. Determine:

- **failing checks**: any `statusCheckRollup` entry whose conclusion is `FAILURE` / `ERROR` / `TIMED_OUT` / `ACTION_REQUIRED` (pending and skipped don't count). A red check on your own PR is actionable; the worker fixes the cause locally, or, when the log shows an infra flake (vendor/tenant 5xx, runner outage, network timeout) and no code change is owed, re-runs the failed jobs itself with `gh run rerun <run-id> --failed` and names the run in its report. Pipeline re-runs are the one gh write a worker may do without approval; every other gh write stays gated.

- **approval**: an APPROVED review whose `author.login` is in `approvers[]`.
- **changes-requested**: `CHANGES_REQUESTED` reviews newer than `state.json[item].lastCheckedAt`, OR a PR whose `reviewDecision` is still `CHANGES_REQUESTED` whatever its age. An old CHANGES_REQUESTED still blocks the merge (a later COMMENTED review from the same reviewer or bot does not clear it), so it stays actionable until it is addressed, dismissed, or replaced by an approval.
- **foreign commits**: per-commit authors from `gh api --paginate repos/<o>/<r>/pulls/<n>/commits`; a commit is foreign if its author login is set and is not your account. On new foreign commits, fast-forward the local branch with `${SCRIPTS}/pull-foreign-commits.sh <repo-dir> <num> <branch> --log <log>` (safe: stashes a dirty tree, skips a diverged branch). Foreign commits are surfaced but do NOT by themselves escalate a quiet item.
- **unresolved bot threads**: the GraphQL `reviewThreads` query (isResolved/isOutdated); unresolved non-outdated bot threads count as actionable.
- **age**: days since the PR's `createdAt`. Open more than 7 days is a flag, not a rule: a PR that stays open that long often waits on work outside its own repo (a platform change, a registration or config PR, a dependency release) that nobody has done yet. It does not make a quiet item actionable by itself, but the item's window checks it (see `references/window-rules.md`) and the Step 6 report adds `⚠️ open <N>d, check outside work` to its row's `state` cell.
- **merge conflict**: `gh pr view --json mergeable,mergeStateStatus`; `mergeable == CONFLICTING` (`mergeStateStatus == DIRTY`) is actionable on its own. The child rebases/merges the base locally and resolves it (never pushes). Retry once if `mergeable` comes back `UNKNOWN`. A conflict is new state since any prior marker, so when `triage.sh` says `skip marker exists ... state changed`, re-dispatch with `--recheck` (see Step 7 item 1); do NOT downgrade it to quiet or a followup.

## Step 4. New activity since last check

For non-approved items, merge PR conversation comments + inline review-thread comments newer than `lastCheckedAt`. Tag `isBot` (login matches `*[bot]`, `dependabot*`, `renovate*`, `github-actions*`, `coderabbitai*`, ...) and `isSelf` (your account). A comment is human-authored iff `!isBot && !isSelf`; only those count as actionable.

## Step 4b. Post-merge runs on your merged PRs

Merged PRs leave every bucket, but a deploy/apply/release workflow that only runs after merge can still fail on them, and nothing above would notice. Run `${SCRIPTS}/post-merge-runs.sh` (read-only, best-effort, also in dry-run; window `profile.discovery.post_merge_days` via `AUTO_NEW_DAY_POST_MERGE_DAYS`, default 3). It lists push-triggered runs on the merge commit of each PR you merged in that window whose current conclusion is red; a run re-run to green drops out. Report each run as a row in a `## Post-merge runs failing` table (`[repo#N](pr-url) | title | workflow | conclusion | [run](run-url)`) placed first in the Step 6 report. Report-only: no worker, no window, no state. The fix usually lives outside your repo (an infra step, a re-run, someone with access), so the operator decides.

## Step 5. Classify (first match wins)

- **inprogress (unstarted)** — an assigned issue with no linked PR. Dispatches to Step 7b.
- **ready-to-merge (approved, and clean)** — an APPROVED review from an `approvers[]` login AND no outstanding blocking condition. Wins over everything **only when clean**. A blocking condition is either: (a) an outstanding `CHANGES_REQUESTED` — the latest non-`COMMENTED` review from ANY reviewer (human OR bot, e.g. `github-actions[bot]`) is `CHANGES_REQUESTED`; or (b) an approver attached an ask (a review body / comment at or after their approval requesting more work); or (c) a merge conflict (`mergeable == CONFLICTING`). When approved but a blocking condition holds, do NOT route here — fall through to **inreview (actionable)** so the PR is dispatched to clear the outstanding change, not parked as merge-ready. (`gh pr view --json reviews,mergeStateStatus` gives both; a `mergeStateStatus` of `BLOCKED` corroborates a review block but is not on its own sufficient, while `DIRTY`/`CONFLICTING` IS a blocker per (c) — a failing check under an otherwise-clean approval is still merge-ready.) Step 7d: in skill mode (`bucket_skills["ready-to-merge"]` set) all approved PRs share ONE claude session running that skill; otherwise it parks a plain-shell window by default, or (when `guards.merge == "auto-on-clean-approval"` and the PR passes the clean-approval check) auto-merges it and opens a claude session + MERGED pager.
- **inprogress (unverified-pr)** — not approved AND the linked PR's author is not you (someone/a bot opened it on your issue). Assess-then-finish on the PR branch (Step 7b).
- **inreview (actionable)** — your own PR that is NOT cleanly approved (no approver approval, OR approved with an outstanding blocking condition per the ready-to-merge rule above), AND ≥1 actionable signal: a new human comment, a CHANGES_REQUESTED review, an unresolved bot thread, a merge conflict with the base branch (Step 3), a failing check on any linked PR (Step 3), or — for an approved-but-blocked PR — the very CHANGES_REQUESTED / approver ask that disqualified it from ready-to-merge. Dispatches to Step 7. (Escape hatch: drop human comments/CRs at or before `myLatestActivityAt` — you already replied; the ball is in the reviewer's court. This escape does NOT apply to an outstanding CHANGES_REQUESTED that is blocking an approval: that stays actionable until resolved.)
- **quiet** — none of the above. No worker dispatch. An own PR that is quiet (not approved, nothing actionable) still gets an **in-review status window** in `AUTO-inreview` (Step 7 item 1), so every open own PR is always one tmux window away. Other quiet items: one-line report only.

A domain pack can refine `inprogress` into sub-workflows by label (via `bucket_skills` + the pack's classifier); the generic engine dispatches `bucket_skills[bucket]` for all of them.

## Linear backend (`ticket_source: "linear"`)

When the active profile sets `ticket_source: "linear"` (a domain pack profile), Steps 1-5 discover + classify via Linear (`mcp__plugin_linear_linear__*`) instead of `gh`. Everything from Step 6 on (report, dispatch, guards, marker/resume, state, weekly) is unchanged. Extra `discovery` fields for this backend: `team` (e.g. "Team Name"); `inprogress_all_teams` (bool, default false; when true the own in-progress discovery ignores `team` and scans the whole workspace, so any in-progress ticket assigned to you is picked up regardless of team; own-review discovery is governed separately by `inreview_all_teams`); `inreview_all_teams` (bool, default false; when true the own IN-REVIEW discovery ignores `team` and scans the whole workspace by assignee, so an in-review ticket assigned to you on ANY team is picked up — e.g. one renumbered onto another team, like ABC-2467 → XYZ-297 on another team; teammate-review discovery in Step 2c stays team-scoped regardless); and `todo_fallback` (default absent/`"none"`; `"top-one"` opts into the empty-In-Progress Todo promotion described in Step 2b, subject to the limits in "CRITICAL: the sweep NEVER (re)assigns; Todo → In-Progress only via profile opt-in").

- **Step 1 (identity).** Current user via `list_users`, matched by the operator's email; cache `me.id`. Approvers: the `approvers[]` GitHub logins clear a PR (a connector's code still lives on GitHub, so approval is still read from `gh pr view` reviews); an optional `approvers_name_re` enables the Linear-name fallback.
- **Step 2 (my work).** `list_issue_statuses` on `team`; keep review statuses (name contains "review") and in-progress statuses (contains "progress", plus `Doing`/`Started`). **Review** discovery: when `discovery.inreview_all_teams` is true, run `list_issues` with `assignee=me.id` + the review statuses and NO `team` (workspace-wide by assignee, so an in-review ticket assigned to you on ANY team is picked up — a ticket renumbered onto another team is still yours); otherwise scope it to `team`. Either way, paginate to `hasNextPage == false`, dedupe by id, and re-verify `assignee.id == me.id` per result. **In-progress** discovery: when `discovery.inprogress_all_teams` is true, run `list_issues` with `assignee=me.id` + each in-progress status name and NO `team` (workspace-wide, so an in-progress ticket assigned to you on ANY team is picked up); otherwise scope it to `team` like the review query. Either way, **paginate until `hasNextPage == false`**, dedupe by id, tag `stage` + `team`. Capture `identifier,url,title,updatedAt,labels[],stage,team`. **Re-verify `assignee.id == me.id`** per result (the MCP filter is flaky); drop mismatches. A cross-team in-progress ticket dispatches to `bucket_skills.inprogress` (label-routed) exactly like a `team` one; its repo is `working_root/<repo from the ticket/PR>`, cloned if absent.
- **Step 2b (empty in-progress).** If zero in-progress tickets survive:
  - **Default (no `discovery.todo_fallback`).** Dispatch nothing to `inprogress`. Do NOT promote a `Todo`/`Backlog` ticket and do NOT `save_issue`/assign, that is forbidden (see "CRITICAL: the sweep NEVER (re)assigns; Todo → In-Progress only via profile opt-in"). A genuinely empty in-progress morning is a valid outcome; report it and move on.
  - **`discovery.todo_fallback: "top-one"`.** Promote exactly ONE `Todo` ticket into `In Progress`, then classify + dispatch it like any in-progress item. Steps: (1) `list_issues` with `team` + `assignee=me.id` + status `Todo` (the `unstarted` status), paginate to `hasNextPage == false`, and re-verify `assignee.id == me.id` per result (drop mismatches); (2) if none, dispatch nothing and report; (2b) **drop any `Todo` blocked by an unmerged ticket.** For each candidate, `get_issue` with `includeRelations: true` and read `relations.blockedBy`; a candidate is disqualified if ANY `blockedBy` ticket is not yet resolved (its status is not a `completed`/Done type AND, when it has a linked PR, that PR is not merged). An empty `blockedBy` passes. If every candidate is blocked, dispatch nothing and report (do NOT promote a blocked ticket just because it is highest priority); (3) else, among the surviving unblocked candidates, pick the single highest-priority ticket, where Linear `priority.value` orders Urgent(1) > High(2) > Medium(3) > Low(4) > No-priority(0) (so rank by `value == 0 ? 5 : value`, ascending), tie-break by newest `updatedAt`; (4) `save_issue` to set its status to the team's `In Progress` status id, then **re-read the issue and confirm the status actually changed** (a `save_issue` success line is not proof, per the connector-write caveat); (5) compute its `workflow` from labels and dispatch through the normal `inprogress` path (`bucket_skills.inprogress` label routing) exactly as if it had been discovered in progress. Never promote more than one; never touch `Backlog`/`Triage`; never set `assignee`. Record the promotion in the Step 6 report with a `⚠️` (the sweep changed tracker state) and note the ticket + why (In-Progress was empty).
- **Step 2c (teammate PRs).** `list_issues` team + in-review statuses, filter `assignee.id != me.id` (drop bot assignees), resolve each linked PR via `list_diffs`, then the same `gh pr view` approval/engagement checks and the same `rank-reviews.sh` ranking and cap as the GitHub backend.
- **Step 3 (PR resolve).** Per ticket, a fresh `list_diffs` with `query=<ticket id>` (or the ticket's GitHub attachments) on every sweep, unioned with `${SCRIPTS}/linked-prs.sh <ticket id>` → EVERY open PR linked to it (+ head branch + repo dir each), never only the most recent and never the URLs already in `state.json` taken on trust (`pr-union.sh` re-checks those live, as in the GitHub backend). For every in-progress ticket, also write its `get_issue` `includeRelations: true` result to `$DATE_DIR/discovery/linear/<ticket id>.relations.json` in `triage.sh --relations` shape (`{blockedBy: [{key, statusType, prs: [{url, state}]}], parent: {key, prs}}`). Approval, changes-requested, foreign-commits, and bot-thread detection all use `gh` exactly as the GitHub backend.
- **Step 4 (new activity).** Merge Linear comments (`list_comments`, newer than `lastCheckedAt`) with the PR conversation + inline review comments. `isSelf` matches the operator's gh logins (PR) / email (Linear).
- **Step 5 (classify + workflow).** Same five labels. For `unstarted-impl` / `unverified-pr`, compute a `workflow` from the ticket's Linear labels to pick which inprogress skill to dispatch, honoring the `bucket_skills.inprogress` map (below). `triage.sh` receives `--linear-status` / `--linear-assignee` / `--me-linear` so its ticket-left-status and reassigned discard cases fire on Linear state.

**`bucket_skills` map form.** A bucket value may be a plain string (dispatch that skill) OR `{ "default": "<skill>", "by_label": [ { "match": "<regex>", "skill": "<skill>" }, ... ] }`. For the map form, test each `by_label.match` (case-insensitive) against the item's labels in order; first hit wins, else `default`. The generic GitHub profile uses plain strings; the work profile uses the map on `inprogress` to reproduce the original bug/new-connector/impl routing.

## Step 6. Report

A single markdown doc printed to the sweep pane AND written to `dates/<TARGET_DATE>-report.md`. The operator reads it first thing in the morning, so keep it short and to the point: tables wherever possible, a few words per cell, no prose paragraphs, omit empty sections. One table per section, grouped by where work was dispatched (dispatched sections first, then approved and quiet), with columns `item | PR | state | next step | window`: `state` carries the `⚠️` flags and `window` is the `AUTO-<session>:<window>` to attach. No em-dashes or double-hyphens. `⚠️` / `⚠️⚠️` is the warning ladder for best-guess judgment calls. A `warnings:` tail block lists any skipped `gh` calls. When `$STATE_DIR/needs-creds.json` exists (`{<name>: {tickets, missing, requestedAt}}`, written by workers that found credentials missing), add a `## Needs credentials` table (`name | tickets | missing | since`), one row per entry. List only; the sweep opens no credentials window.

## Step 6.7. Same-repo worktree isolation

After all three dispatch lists are built and marker-filtered, before any spawn, group surviving windows by repo dir. Any repo with two or more windows this sweep gets `USE_WORKTREE=true`: that child works in `~/worktrees/<repo>/<branch>` (guards re-applied inside) so two children never fight over one working tree. Deterministic, never prompts the operator.

## Step 7 / 7b / 7c. Dispatch

The three dispatched buckets share one shape (per-window build → side-effect files → append to create.md → spawn):

1. **Build the window list.** For each item, run `${SCRIPTS}/triage.sh` (dispatch / resume / skip / discard). It checks the marker (skip if fresh, unless `--force`), runs `marker.sh is-abandoned` for crash recovery, and searches prior dates for a resume manifest. Drop discarded items with a one-line note. For `inprogress` items pass `--relations "$DATE_DIR/discovery/linear/<ITEM>.relations.json"` (when written) and `--updated-at <ticket updatedAt>` (a fallback marker older than the ticket's last update is ignored). `defer blocked-by <KEY>` is final: no worker, no follow-up window, one report row (`deferred: blocked by <KEY>`). `drop done-no <date>: <reason>` is final too (an `inprogress` item whose latest prior worker finished with verdict `no`, so there is nothing to implement): no worker, no follow-up window, one report row (`dropped: worker verdict no on <date>, <reason>`). Only `--force` brings it back. Act on the reason code triage prints; do not override it by judgment (only `--force` changes the outcome).

   **Own in-review PRs always get a window in `AUTO-inreview`, never in `AUTO-followup`.** An actionable PR that triages `dispatch` gets the worker child (items 2-4). **An in-review PR that a prior sweep already worked (triage `skip`/`resume`, or any earlier marker or `<ITEM>.done.json`) that still gets a worker (new feedback since, or the operator asks) is invoked with `--recheck`, not `--force`.** That tells the worker it already ran once: it checks whether the feedback that came in since that run is already fixed, and only fixes what isn't, with no full re-investigation. Use `--force` only when the operator explicitly wants a full redo. Every other own open PR that is not cleanly approved (quiet, or triaged `skip`/`resume`) gets an **in-review status window** instead:
   - **Page shape (both the in-review and the follow-up body file, `<inreview|followup>-<ITEM>.body.md`).** The body file IS the window's page (`rtm-window.sh` opens it directly, in nvim when present, reloading as it changes), so lay it out top to bottom as:
     1. `# How to run and verify`, written for the operator doing it by hand from a fresh shell with zero context: **Where** (repo path, branch, PR, the commits on it, any unpushed ones); **Setup** (`cd`, env loading, any mock server, dev environment or test account the check needs); **Run it** (numbered copy-pasteable commands, each with an `expect:` line holding the output a prior run actually saw); **See the difference** (the same command on the base commit, when cheap); **Not verified** (each gap with its blocker, or `none`). Reuse the prior run's page (`dates/<D>/dispatch/<ITEM>.brief.md`, its `goal-eval.md` / done manifest) when one exists; else derive it from the PR's test plan and the repo's docs, and write `not recorded` for anything you can't source. Never invent an expected output.
     2. `---`, then `# <TICKET>: <title>` and the FULL ticket description, verbatim (no summary, no truncation), then the ticket url.
   Nothing else goes on the page: no status table, no `Recommended:` line. Those go in a sidecar `<inreview|followup>-<ITEM>.status.md` (specified below), which the window's claude reads but the page never shows.
   Where it stands is NOT on the page: the window's claude ends its report with the closing block (`~/.claude/skills/report/references/format.md`, see `references/window-rules.md`). The window's claude session keeps section 1 current as it commits or verifies things and never touches anything below `---`.
   - Write the sidecar `$DATE_DIR/dispatch/inreview-<ITEM>.status.md`: one header line (`<TICKET> · <repo> · <short title>`), then a small markdown table with rows `Status` (Linear), `PR`, `Open for` (days since the PR was created; append `⚠️ check outside work` past 7 days), `Branch` (plus `N local commits not pushed` when any), `Reviews` (who reviewed and their latest state, or `none yet`), `CI` (`green` or the failing check names), `Open threads` (count, and who has the ball), `Bot summary` (blocking / suggestion counts from the latest bot review). Then one `Recommended:` line, e.g. `waiting on reviewers, nothing to do`, `push the local commits`, `answer <reviewer>'s question on <file>`. Never recommend a re-review ping or a top-level recap comment. Keep it to ~12 lines.
   - Open it with `${SCRIPTS}/rtm-window.sh --session AUTO-inreview --window <ITEM>-<repo>#<pr> --repo-dir <repo> --branch <branch> --status inreview --body-file <body> [--review-diff <base>]` (pass `--review-diff` only when there are unpushed commits or a dirty tree). The left pane is a claude session on the branch that does the safe local work on its own: it checks every unresolved thread against the code at HEAD (fixing and committing locally any reply that promised a change the code lacks), flags stale blockers (a superseded bot CHANGES_REQUESTED, an infra-flake check it reruns, a base-branch conflict it resolves locally), and drafts (never posts) replies only to threads that still need a real answer, via `add-comment` draft-only mode (never a re-review ping or a recap). Then it reports and waits. It never pushes, posts, resolves threads or merges.
   - In the Step 6 report, list these in the `In review, waiting` table, one row each (`window`: `AUTO-inreview:<window>`).

   **An `inprogress` item whose state changed since the prior dispatch gets a worker, not a follow-up window.** When `triage.sh` prints `skip ... (state changed since prior dispatch ...)` for an `inprogress` item, dispatch the worker child (items 2-4) with `--force`, exactly like a fresh `dispatch`. State changed covers new commits on the PR, a PR that left draft, new reviews or comments, a new conflict, and a base branch that moved. Note the cause in the report row's `state` cell. Example: on 12-16 an in-progress ticket whose PR left draft, had its commits pushed and fell behind main got only a follow-up window, and was reported as "already handled". Do not repeat that. Only an unchanged skip (or a `resume`) falls through to the follow-up window below.

   **When an `inprogress` item triages `skip` (state unchanged) or `resume` because a PRIOR SWEEP already worked it, do NOT just note "skipped" in chat.** That prior work is the whole point of the sweep and needs the operator's eyes, so **open a follow-up window** for it (the recommended actions belong in a dispatched window, not only the chat report). Follow-up windows are for `inprogress` items only:
   - Resolve its CURRENT state: local commits on the branch vs `origin` (`git -C <repo> log --oneline @{upstream}..`, or vs the base branch when unpushed), whether a PR now exists and its review/CI/merge state, and the ticket's Linear status.
   - Write a SHORT sidecar (`$DATE_DIR/dispatch/followup-<ITEM>.status.md`) — a compact **markdown table** of the key facts, NOT prose and NEVER a JSON blob. One header line (`<TICKET> · <repo> · <short title>`), then a small table with rows like `Status`, `PR`, `Open for` (as in the in-review body, when a PR exists), `Branch`, `Prior sweep` (pointer to `dates/<D>-report.md`), plus a REQUIRED `Live tenant tested` row placed right after `Status`, whose value is exactly `yes` or `no: <one-line blocker>` (e.g. `no: no tenant in 1Password, vendor trial is sales-gated`). Derive it from the prior run's `done.json` `reason` and report verdict; mock-server / unit-test runs are NOT live, so "mock e2e green" alone means `no`. If the prior artifacts don't say, write `no: not recorded`, never omit the row. Then the change sections, written for a reader with zero context. Check each of `profile.followup_change_categories` first, then always `New behavior` and `Not normally done` (new transport, unusual refusals, extra permissions, untested paths). Emit a `<category>` heading with short plain-words bullets (what, where, for whom; no code names unless the reader needs them to find it) ONLY for categories the change actually hits; a category with nothing is omitted entirely, never written as `no` / `none`. Derive them from the diff against the base, not from commit titles. Then a single `Recommended:` line with 2-3 numbered next steps (push + open PR; rebase; address a reviewer; get an approver + merge; nothing, already merged). Write each step for a reader with zero context: a step that names a decision or a term (a config field, a reviewer's ask, a blocker) must say in plain words what that thing is, who asked for what, why it is blocked, and what each option means. Bad: `Decide on the external ID: file a runtime ticket or ship as-is`. Good: `Reviewer wants the external ID (a shared secret the customer's role requires before it lets us in) generated by us, not typed by the customer; the runtime has no random field yet. Either file a runtime ticket and hold the PR, or ship customer-chosen and ask the reviewer to accept it`. Steps may run past one line when that's what it takes. When a step cites a reviewer, quote their words verbatim and keep our own findings separate; never put a blocker or condition in a reviewer's mouth that they did not write. When `Live tenant tested` is `no`, the push/PR step must read `push + open PR as live-unverified (or get a tenant first)` so the ship-unverified call is explicit. Keep the whole file to ~15 lines: the pager is a glance, the detail lives in the repo/PR. If a stray JSON manifest got appended to this file by a prior worker, overwrite it clean.
   - Open the window with `${SCRIPTS}/rtm-window.sh --session AUTO-followup --window <ITEM>-<repo>[#<pr>] --repo-dir <repo> --branch <branch> --status followup --body-file <body> [--review-diff <base>]`. The `followup` shape gives a **claude session on the branch** in the left pane (seeded with the body as context) that finishes the item autonomously, with no questions to the operator: resolves open questions itself, runs live checks, tests, lint and the pre-PR reviews, fixes and commits locally, then stops before push / PR create / merge and ends with a short report. **When there are local changes to review** (unpushed commits or a dirty tree), pass `--review-diff <base>` (e.g. `origin/<default-branch>` or the merge-base): the right side then shows the ticket-summary/recommended-actions pager on top AND a **Hunk** pane (`hunk diff <base> --exclude-untracked`) below it, so the operator gets the summary and the diff next to the claude pane. When there's nothing local to review (e.g. the work is a PR already on origin), omit `--review-diff` and the right pane is just the pager. Dedupes/replaces by window name on re-run.
   - It is NOT re-dispatched to a worker child (that would duplicate the local work) unless `--force`. In the Step 6 report, add just one row per item (`state`: already handled, `window`: `AUTO-followup:<window>`). This follow-up window is the default for an unchanged `inprogress` skip/resume, not a silent drop. An own open PR never shows up only as "already handled": its row still names the PR, its review state and the next step.
   - **Repeat-groundhog check (self-resolve, don't re-ask).** Before writing today's body file, check the most recent prior `followup-<ITEM>.status.md` (or `.body.md` before 0.1.35) for this item. If today's recommendation would be unchanged from that prior one AND the recommendation itself is an abandon/superseded call — e.g. a parent/umbrella ticket whose real work now lives entirely in separate child tickets that already have their own PRs, or a prior body already said "no new work needed here" — do not open a third (or later) window just to re-state it. Instead call `${SCRIPTS}/mark_done.sh --bucket <bucket> --key <ITEM> --repo-dir <repo> --forever --outcome skip --reason "<why, name the superseding tickets/PRs>"` yourself, skip the window, and add one line to the Step 6 report instead (`<ITEM>: superseded by <children>, marked done forever, no window opened`). This is local bookkeeping, not a push/PR/merge, so it does not need the operator's go-ahead. Reserve the followup window for recommendations that still need the operator's judgment call (push readiness, rebase timing, which PR to merge, addressing a reviewer) — those keep getting a window every time state changes; only "there is nothing left to ship here" self-resolves.
2. **Side-effect files (real run only).** Write the dispatch payload JSON under `$DATE_DIR/dispatch/`, write the marker (`${SCRIPTS}/marker.sh write ...`) to the in-repo `.<bucket>/<ITEM>.md`, the per-date copy, and the `$DATE_DIR/markers/` mirror. Record `markerPath` in `state.json`.
3. **Append to create.md.** One `## AUTO-<rank>-<bucket>` section, one `### Window: <name>` per item, each with a `#### bootstrap` block (`${SCRIPTS}/bootstrap-window.sh --profile <own-work|review> --date-dir <d> --repo-dir <r> [--ticket <t> | --window <w>] --final-cwd <working_root>`) and a `#### claude invocation` line (`claude --dangerously-skip-permissions "/auto-new-day:<bucket> [--worker <skill>] [--no-subagents] <arg>"`). Everything after the flow name is exactly the worker's args. Pass `--worker <skill>` only when `bucket_skills[bucket]` is the map form, with the skill the label routing picked (the flow cannot see labels, and the saved plan then replays the same worker). A plan saved before 0.1.56 names the worker directly (`"<bucket_skills[bucket]> ..."`); replay runs it as written, which still works. The `--dangerously-skip-permissions` flag is mandatory: dispatched children run unattended and must not stall on a permission or folder-trust prompt (`tmux-dispatch.sh` documents the same, and `launch-auto-new-day.sh` / `rtm-window.sh` already pass it). Keep this format stable, it is what Step 0.5 / date-replay parse.

   **`<name>` for `inreview`/`inprogress`/`followup` is `<ITEM>-<repo>#<pr>` (the main PR number; drop `#<pr>` only when the item has no PR yet), never a bare ticket ID.** Same convention the followup window already uses (item 1 above). `<repo>` is the repo's own name (e.g. `repo-a`), NOT the checkout directory's basename — under `USE_WORKTREE=true` (Step 6.7) the checkout lives at `~/worktrees/<repo>/<branch>`, whose basename is the branch, not the repo. Derive it from the git remote instead: `basename -s .git "$(git -C <r> remote get-url origin)"`. A bare ticket ID leaves every tmux window and log file for a multi-connector sweep looking identical until you attach; the repo suffix makes the window list scannable on its own (`tmux list-windows`, the `create.md` outline, `$DATE_DIR/logs/*.log` filenames all read directly off this name). `inreview-others` windows are `<repo>#<pr>` (e.g. `repo-foo#42`).
4. **Spawn (real run only).** `${SCRIPTS}/tmux-dispatch.sh <session> <win> <cwd> <bootstrap-cmd> <slash-invocation> --log <path>`, where `<win>` is the same `<name>` computed in item 3 (`<ITEM>-<repo>#<pr>` for `inreview`/`inprogress`). It creates the session on the first window and dedupes by window name. `queued` means the window exists but waits for a worker slot (`caps.max_workers`) and launches by itself once one frees up; count it as dispatched, put `queued` in the report's `state` column, and keep going. Use `${SCRIPTS}/refresh-decision.sh` to decide dispatch / skip / poke / replace for an already-running window. (Each dispatched skill opens its own PR/ticket context pager at close via the shared `dispatch-closing.md` contract, so the engine does NOT add a pager pane here. `followup` and `ready-to-merge` windows get their pager from `rtm-window.sh`.)

Bucket → session → profile → skill:

- `inreview` → `AUTO-inreview` → guards `own-work` (with gh shim) → `/auto-new-day:inreview` → `bucket_skills.inreview`.
- `inprogress` → `AUTO-inprogress` → guards `own-work` → `/auto-new-day:inprogress` → `bucket_skills.inprogress`. The `unverified-pr` variant tells the child to assess the existing PR first, then finish gaps as local commits.
- `inreview-others` → `AUTO-inreview-others` → guards `review` (no gh shim) → `/auto-new-day:inreview-others` → `bucket_skills["inreview-others"]`, prefixed by any `review_chain` skills. Never posts, never asks.

### Operator-requested dispatch (one item, outside a sweep)

When the operator names one item to dispatch ("dispatch <ticket-url>"), check its blockers before you spawn anything. "dispatch X" does not mean "skip the checks".

1. **Find the blockers.** Read the item's blocked-by relations (Linear `get_issue` with `includeRelations: true`; on GitHub, a "blocked by #N" / tracked-by link in the body). Also read its description for start conditions ("do not start until <X> is recorded on <blocker>").
2. **Check each unresolved blocker live.** Look at its status, every linked PR (review state, CI, mergeable, merged), and whether the start condition is met. Check where that condition would be recorded: the blocker's comments, and its last worker's `goal-eval.md` / `done.json`.
3. **Clear what you can within the local-only contract.** If the gap is work a window can do locally (a fix, a conflict, red CI, a read-only check), dispatch the blocker's window first, using the normal path for its bucket. What a window can't do does not clear the blocker: a review only someone else can give, a push, a post, a merge, or a write the operator's hooks forbid (for example a write to a chat workspace). Never tell a worker to do one of those writes.
4. **Decide.** If every blocker is resolved, dispatch through Steps 7.1 to 7.4. If any blocker is still open, do NOT dispatch. Report one row per blocker (`blocker | what is missing | who can clear it`) and ask the operator whether to dispatch anyway. This flow is interactive, so asking is allowed here, unlike in the sweep. Dispatch past an open blocker only after the operator says so, having seen that list. When they do, put the open blockers in the worker's args.

On 2026-12-18 a hand-requested dispatch spawned right away, even though the ticket was blocked by an unreviewed, unmerged PR and its description said not to start until a live check on the blocker was recorded. The first thing the worker tried was that check, a write the operator's hook forbids. It was stopped with no work done.

## Step 7d. Approved → AUTO-ready-to-merge

Two mutually-exclusive modes. If `bucket_skills["ready-to-merge"]` is set, use **skill mode** and skip the per-PR mode entirely; otherwise use the per-PR **auto-merge / parked-shell** mode.

### Skill mode (`bucket_skills["ready-to-merge"]` set)

Open ONE `AUTO-ready-to-merge` claude session running that skill through the `/auto-new-day:ready-to-merge` flow (it sets the wait-for-approval rules first), and stop: no auto-merge, no per-PR parked/merged windows, `guards.merge` is ignored. The skill (e.g. `/my-prs`) is the operator's own merge cockpit — it lists every approved/ready PR and the operator merges (and, for the connector pack, cuts releases) from there interactively. Build it once per sweep:

```
${SCRIPTS}/rtm-window.sh --session AUTO-ready-to-merge --window ready-to-merge \
  --repo-dir <working_root> --status skill --skill "<bucket_skills['ready-to-merge']>" \
  --body-file <f> --out-dir <date-dir>
```

`<f>` is a short caller-written list of this sweep's approved PRs (one `[repo#N](url) — <ticket> <title>` bullet each) shown in the right pager for context. The session is UNGUARDED (no push-block / gh shim) because the operator acts in it directly. Do NOT auto-merge and do NOT record merges/`state.json`/weekly lines in this step — the skill's own run owns the merge and its "Worked on" bookkeeping when the operator acts. If there are no approved PRs this sweep, open nothing (and kill a stale same-day `ready-to-merge` window). One session covers all approved PRs, so there is no per-PR dedupe.

### Auto-merge / parked-shell mode (no `bucket_skills["ready-to-merge"]`)

One window per approved PR (deduped). Reconcile away windows whose PR later merged or lost approval.

Default (`guards.merge` absent or `"blocked"`): a plain-shell window parked on the PR branch with a merge-readiness summary. No child claude, the sweep NEVER merges.

Opt-in (`guards.merge == "auto-on-clean-approval"`): the sweep MAY merge, but ONLY when the PR passes the clean-approval check. For each approved PR (`gh pr view <url> --json reviews,comments,mergeable,mergeStateStatus,state,statusCheckRollup`):

1. Approved by an `approvers[]` login (already true to be in this bucket); record the latest such APPROVED `submittedAt` as `approvedAt`.
2. NO comment authored by any `approvers[]` login after `approvedAt` — across conversation comments, review-body comments, and inline review-thread comments. A follow-up from an approver means the ball may be back in your court; do NOT auto-merge, fall back to a parked shell and flag it.
3. Not already merged/closed, `mergeable != CONFLICTING`, and no failing/pending required checks in `statusCheckRollup` (all green/neutral/skipped). Any red or pending check → do NOT merge, park + flag.

If all three hold, merge with the repo's configured method (e.g. `gh pr merge <url> --squash`), then build the window with `${SCRIPTS}/rtm-window.sh --status merged` (a claude session cd'd to the repo on the left, a `less` pager on the right showing the ticket description under a big MERGED banner + who/when merged). If any check fails, build it with `--status parked` instead and note why in the Step 6 report. A non-approver comment after approval does NOT block the merge (only `approvers[]` follow-ups do). Record the merge (`mergedBy`, `mergedAt`) in `state.json` and archive the ticket in Step 8. For every PR merged this way, ALSO record a weekly-report line under "Worked on": `${SCRIPTS}/weekly-report.sh add-item --date <DATE> --section "Worked on" --key <pr-url> --bullet "[<repo>#<n>](<pr-url>) <title> ([<ticket>](<ticket-url>))"` (Step 9). Match the report's markdown-link bullet style and embed `<pr-url>` in the bullet so the `--key` dedup finds it on re-runs. A merged item belongs under "Worked on" like any other work you did; it is not flagged differently.

`rtm-window.sh` args: `--session AUTO-ready-to-merge --window <w> --repo-dir <d> --body-file <f> --status <merged|parked|skill> [--branch <b>] [--merged-by <login>] [--merged-at <iso>] [--skill "<slash>"]`. The body-file is the caller-written ticket id/title/url/summary; the script prepends the banner + status line and opens the pager pane.

## Step 7e. Shared libraries and the PRs that use them → AUTO-head-reviews

Skip when the profile has no `discovery.review_repos`. A library whose code lands straight on its default branch has no PR, so no bucket above ever sees it. The script does the whole step; do not compose any of it by hand:

```bash
"${SCRIPTS}/head-reviews.sh" dispatch --profile "<profile path>" --date-dir "$DATE_DIR" [--dry-run]
```

It reads each library's default-branch head and your open PRs that use the library, opens one window per commit not reviewed yet, and appends them to create.md. Its ledger (`$STATE_DIR/head-reviews/<owner>/<repo>/<sha>.json`) makes this once per commit: a finished review is never repeated, and a window that died without a report is retried on a later day, 3 attempts at most. Do not pass the sweep's `--force` to it unless the operator asked to redo these reviews.

This is separate from the PR's `AUTO-inreview` window: that one handles feedback, this one reviews the commit. Exit 3 means one lookup or spawn failed; the other rows still ran, so report it under `warnings:` and go on.

Report every printed row in a `## Shared library reviews` table (`repo | commit | state | window`). `state` is `status` plus `reason`; mark `stuck` and `error` with `⚠️`, and a `reviewed` row with verdict `no` too, naming its report file, because its findings are still open.

## Step 8. Persist state + archive

`state.json` is schemaVersion 2 (per-item entries under `.items`, teammate PRs under `.reviewedPRs`; `run-sweep.sh` migrated it). Write it per item with `${SCRIPTS}/state.sh` (flock-serialized), never by rewriting the file: `state.sh set <ITEM> '{"lastCheckedAt": "...", "prUrl": "...", "extraPrUrls": [...], "markerPath": "..."}'` for items still active, `state.sh set <pr-url> '{"reviewedAt": "..."}'` for teammate PRs, `state.sh done <ITEM> --outcome left-status` for an item that left active status (archives it to `done/<ITEM>.json`; also `rm -f` its `markerPath`). Top-level `lastSweepAt` is the one whole-file write: `jq '.lastSweepAt = "<iso>"' state.json | ${SCRIPTS}/state-write.sh`. Skipped-on-error items do NOT advance. Skipped entirely in dry-run and date-replay.

Then close the day's books (also in date-replay, never in dry-run): `${SCRIPTS}/reconcile.sh --date-dir "$DATE_DIR"` (a worker whose window is gone or idle with no done/blocked file gets `<ITEM>.failed.json` and a `state.sh fail`; one metrics row per finished item), then `${SCRIPTS}/day-status.sh --date-dir "$DATE_DIR"`, which writes `dates/<DATE>-outcomes.md`. Add its one-line count and the file path to the top of `dates/<DATE>-report.md` and of your final message.

Then run `${SCRIPTS}/prs-status --baseline` (same skips). It snapshots your open PRs so the `prs-status.timer` (every 15 min, weekdays 06:00 to 21:00 in `tz`, installed by `launch --install`) only reacts to activity after this sweep: a new human comment / review, CI turning red, or a new conflict on one of your PRs is sent to the live claude window already on that PR (same ticket window or same branch), or opens a new `AUTO-inreview` window running `bucket_skills.inreview --recheck`. Log: `$STATE_DIR/prs-status.log`.

## Step 9. Weekly report

`upsert` does NOT auto-summarize — it reads the day's bullets from stdin (or `--bullets-file`), and with none it records only a `- (no dispatchable work this sweep)` placeholder. So YOU compose a short markdown bullet list of THIS sweep (own-work dispatched, in-progress dispatched, teammate reviews dispatched, quiet, notable skips/warnings — one `- ` bullet per line, high-level, no file paths) and PIPE it in:

```bash
printf '%s\n' \
  "- Own In-Review: ABC-123 (repo-a#139) -> the fix-bug wrapper; ABC-124 quiet." \
  "- In-Progress: ABC-125/126 (repo-b, covered by PR #10), ABC-127 (repo-c devices)." \
  "- Reviews dispatched: repo-a#7, repo-b#179." \
  | "${SCRIPTS}/weekly-report.sh" upsert --date <DATE>
```

This writes the day-keyed narrative section (idempotent per date — a re-run REPLACES that day). It is separate from the structured `## Slack summary` block, which is built only from `add-item` "Worked on" / "Reviewed teammate PRs" lines (auto-merges in Step 7d, posted reviews) — dispatched-but-in-flight work belongs in the narrative bullets here, not the Slack summary. Then ALWAYS run `${SCRIPTS}/weekly-report.sh show --if-friday` to surface it: that opens (or refreshes) the `AUTO_weekly_report` tmux session with the week file rendered in `mdp` (browser, best-effort) AND opened in the operator's viewer (neovim when present, else a `less` pager). The `--if-friday` gate makes it a no-op except on the week's report day (normally Friday; the last non-holiday weekday otherwise, computed in `tz`), so it is safe to run every sweep. Best-effort, never aborts the sweep.

**Skipped items never appear in the weekly report.** Any item the operator marked skipped, a `$STATE_DIR/done/<key>.done.json` with `outcome: "skipped"` (written by `mark_done.sh`), is excluded: `weekly-report.sh generate` drops it, and no dispatch/recording path may `add-item` it. This is distinct from other `done/` records (`outcome` merged / approved / left-status), which are NOT skips and stay. A review also only earns a "Reviewed teammate PRs" line when the operator actually posted an approval or comment on it (the sweep never posts), so a drafted-but-unposted or skipped review is never recorded.

### Step 9b. Weekly own-work inference (report day only)

The sweep records what IT dispatched, which misses work the operator did outside the sweep (PRs merged mid-day, tickets hand-moved to Validation/Done). On the week's report day ONLY (the same day `show --if-friday` will actually surface the report; on any other day skip this whole step), infer the operator's own completed work for the week from the ticket source and their PR authorship, and fold it into the "Worked on" lines BEFORE calling `show`. This is what makes the report self-populate without the operator listing their week by hand.

Compute the week's Monday in `tz` as `<MON>` (the `date -d "<TODAY> -$(( $(date +%u) - 1 )) days" +%F` the helpers already use). Then:

1. **Authored PRs (primary signal, works on every backend).** `gh search prs --author=@me --merged --merged-at=">=<MON>"` and `gh search prs --author=@me --state=open` (keep the open ones whose `updatedAt >= <MON>`), across the org. Each PR title carries its ticket id (e.g. `ABC-1234`); parse it out. For each PR, `add-item --section "Worked on" --key <pr-url> --bullet "[<repo>#<n>](<pr-url>) <title-minus-ticket> (<TICKET>, merged|open)"`. The `--key <pr-url>` dedups against the Step 7d auto-merge recorder and against re-runs, so the same PR never doubles. Group multiple PRs on one connector into a single bullet when it reads cleaner (one `--key` per group, e.g. the connector name), but never drop a PR.
2. **Do NOT infer own-work from a Linear branch-name prefix.** A ticket's `gitBranchName` prefix (e.g. `alejandrobernal/...`) is NOT proof the operator did the work: Linear stamps that prefix at creation and it survives reassignment, so tickets the operator only *reviewed* (or that were briefly theirs) still carry it. Using it as the signal produces false positives (e.g. claiming a whole Meraki batch the operator merely reviewed). **PR authorship (item 1) is the only reliable own-work signal.** If a finished ticket genuinely has no operator-authored PR (bundled into a sibling PR, or a docs/config-only status move), only record it as "Worked on" when you can positively confirm the operator did it — the operator authored the sibling PR that carries it, or they say so — never from the branch prefix or the assignee field alone. When you cannot confirm, leave it out (a teammate PR the operator reviewed belongs under "Reviewed teammate PRs", not "Worked on").
3. Idempotent + additive: this step only ever `add-item`s (never rewrites the narrative), and every `--key` is stable, so running it on every sweep would be harmless; gating it to the report day is purely to save the `gh`/Linear calls. The narrative day-sections from Step 9 stay the record of what the SWEEP did; Step 9b is the record of what the OPERATOR shipped.

## Output discipline

The sweep's own chat output is the report (Step 6) plus the spawn results. No narration between steps beyond one-line status. Once windows finish, `${SCRIPTS}/closing-digest.sh [<date>]` prints each item's header, next move and `Merge:` line on one screen, from the `closing.md` files the report skill's Stop hook saves under `~/reports/<date>/`. The operator reads the report and attaches the sessions they care about:

```bash
tmux attach -t AUTO-inreview         # every open own PR: worker windows for actionable ones, status windows for the rest
tmux attach -t AUTO-inprogress
tmux attach -t AUTO-inreview-others
tmux attach -t AUTO-head-reviews      # shared libraries and the PRs that use them, once per commit
tmux attach -t AUTO-ready-to-merge
tmux attach -t AUTO-followup          # in-progress items already worked by a prior sweep: state + recommended actions
```

A new day's sweep never overrides the prior day's sessions. When it dispatches, `tmux-dispatch.sh` / `rtm-window.sh` first archive any same-named session left from an earlier calendar day, renaming it with the weekday it was created on (`AUTO-inreview` → `AUTO-inreview-tuesday`), then create a fresh one for today. So `AUTO-<bucket>` is always today's; a prior-day session that is still around sits under `AUTO-<bucket>-<weekday>` until the next sweep's Step 0.7 closes its windows (logged to `$STATE_DIR/closed-windows.md`, resumable with `claude --resume`). Same-day re-runs and date-replays are untouched, they keep adding to the live session as before.
