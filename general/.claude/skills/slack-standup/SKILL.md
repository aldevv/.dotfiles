---
name: slack-standup
description: Draft my reply for a team's virtual standup thread in Slack, a few short bullets of what I did today, built from my real GitHub and issue-tracker activity. Triggers on "/slack-standup", "standup", "give me a standup", "write my standup", "what do I say in standup", "standup from today's work". Optional args are a day (`yesterday`, `2026-11-10`; default today) and a GitHub owner to scope to. Prints the text for me to paste and never posts to Slack. Not for a weekly report or a PR status table.
argument-hint: "\"[day] [github-owner]\" e.g. `yesterday`, `2026-11-10 my-org` (defaults: today, every owner, or `$STANDUP_GH_OWNER`)"
---

# slack-standup

Turns what I actually did today into a short standup reply, in the style people use in a standup thread. Read-only: it prints the text and I paste it myself (Slack writes are forbidden, see `~/.claude/rules/slack.md`).

## Step 1. Resolve the day and scope

No arg means today (local time). Resolve `yesterday` or a date with `date -d`. A second arg (or `$STANDUP_GH_OWNER`) scopes GitHub to one owner. If cwd sits under a project tree whose `CLAUDE.md` names a `gh` account to use, switch to it first (`gh auth switch -u <account>`).

## Step 2. Gather what I did (facts only)

Only things I did that day count. A PR that others touched while I did nothing on it doesn't count.

1. **GitHub:** `scripts/gather.sh <YYYY-MM-DD> [owner]` (relative to this skill's directory). For each PR I touched, it prints whether I opened it or merged it that day, plus my commits, reviews, PR comments and inline replies.
2. **Issue tracker, if one is connected** (a Linear, Jira or similar MCP server): list issues assigned to me and updated that day. Keep only status moves I made that day (picked something up, moved it to review or validation) and issues I created. Skip this step when no tracker is connected.
3. **Local work not on GitHub yet:** if an `auto-new-day` sweep report exists for the day (`$AUTO_NEW_DAY_STATE_DIR/dates/<day>-report.md`, else `state_dir` from `~/.config/auto-new-day/profile.json`), skim it for local-only work worth a line (a fix committed but not pushed). Skip the sweep's own bookkeeping (windows opened, drafts written).
4. **Check push state yourself.** A sweep report's "not pushed" goes stale within hours. Before writing "pushing soon" or similar, compare the local branch with the PR head (`git log @{u}..` in the checkout, or the PR's `headRefOid`). If the commits are on the PR, it's pushed.

Drop:
- review drafts that were never posted
- sweep or tooling noise
- anything I can't point to a commit, comment, review, PR or status change for

## Step 3. Write the bullets

Write it the way teammates do in the thread: short casual lines, each starting with a verb, saying what I did and what I'm on now.

**Default shape, use this one** (the version I liked; one line per PR, the PR's full URL at the end):

```
• opened a PR to keep user IDs out of the sync logs https://github.com/<org>/<repo>/pull/135
• opened another PR so syncs recover from expired tokens https://github.com/<org>/<repo>/pull/136
• addressed comments on the inactive roles PR https://github.com/<org>/<repo>/pull/69
• working on getting the revoke PR merged https://github.com/<org>/<repo>/pull/73
```

More examples of the voice (genericized from real team posts):

```
• manual tested my local billing changes
• opened a PR for the sync part
• created another ticket for the rest, it needs more decisions
• more code reviews
```

```
• addressed comments on my search PRs and moved two tickets to validation
• fixed the bug QA reported
• currently working on the payments PR, addressing comments
```

```
• working on the importer
• addressing review comments on the billing and search PRs
• doing code reviews
```

Rules:
- **Keep it simple.** A line says what I did, in the words a person would use out loud. No reviewer names, no implementation details, no explanation of what the change does. A short reason is fine only when it's the point (`created another ticket, it needs more decisions`).
- 2 to 5 lines, one line each, starting with a verb (`fixed`, `opened`, `addressed`, `working on`, `moved`). Name the project in plain words inside the line (`the billing PR`, `my search PRs`), not as a `billing:` prefix.
- One line per piece of work. Usually that's one PR. A main PR and its companion config or docs PR share a line, with the main PR's URL.
- End every line that's about a PR with that PR's full bare URL (`https://github.com/...`), never a markdown link and never just `#123`. A line about non-PR work (code reviews, a ticket) has no URL.
- Never say I "merged" something. A PR I merged that day becomes `created a new release for <project>` (e.g. `created a new release for the billing connector https://github.com/<org>/<repo>/pull/137`).
- Teammate reviews collapse into one line (`code reviews`, `more code reviews`) and appear only if a review or comment was actually posted.
- Optional last line for what I'm on now or what's waiting (`currently working on X`, `working on getting the other PRs merged`). Leave it out when there's nothing.
- Start every line with a `• ` bullet. No greeting, no sign-off, no em dashes.

## Step 4. Humanize and print

Run the draft through the `humanize` skill (required for any Slack text, per `~/.claude/rules/writing-style.md`). Then print the final bullets in a plain code block so I can copy them, plus one line under it naming anything left out and why (e.g. "skipped: review drafts, never posted"). Don't post, don't draft into Slack.
