# Dispatch closing contract — context pager pane + closing report

The engine's copy of the two end-of-run behaviors every auto-new-day-dispatched skill owes the operator: a **context pager pane** and the **closing block**. The engine's generic skills read this copy; a domain pack keeps one extended copy of its own. The block's shape is not defined here: it is `~/.claude/skills/report/references/format.md`. The auto-new-day dispatch sends a bare slash (`/<skill> <url>`); the skill self-applies everything here from the `$AUTO_NEW_DAY_*` env, so nothing is injected into the tmux window.

## When this runs

ONLY when the skill is running under an auto-new-day dispatch, i.e. `$AUTO_NEW_DAY_DATE_DIR` is set. Skip the whole file for manual/interactive invocations (the operator is present; no pager. The skill still prints the closing block per its own steps).

Two profiles, keyed by which env var the bootstrap exported:
- **own-work** (`$AUTO_NEW_DAY_TICKET` set) — the pack's wrapper skills. Pager is built from the Linear ticket; closing block is the own-work kind.
- **review** (`$AUTO_NEW_DAY_WINDOW` set) — the review wrapper skill. Pager is built from the PR + linked ticket; closing block is the review kind.

Do these as the FINAL steps of the run, AFTER `/report` (own-work) or the answer-draft pane is open (review — `the review wrapper skill` never posts and never asks to post; see its "CRITICAL: Close model").

## 1. Context pager pane (best-effort)

Skip silently if `$TMUX` is unset, or `less`/`fold` is missing. The closing report block (section 2) is still mandatory even when the pager is skipped.

Key derivation:
- own-work: `KEY="$AUTO_NEW_DAY_TICKET"`, brief at `$AUTO_NEW_DAY_DATE_DIR/dispatch/$KEY.brief.md`.
- review: `KEY="review-$AUTO_NEW_DAY_WINDOW"`, brief at `$AUTO_NEW_DAY_DATE_DIR/dispatch/$KEY.brief.md`.

Build the brief:
- **own-work:** fetch the ticket via Linear MCP `get_issue` (id = `$AUTO_NEW_DAY_TICKET`); capture `title`, `description`. Shape: `# <ticket>: <title>` → `author: <PR author login>` (from `gh pr view <prUrl> --json author` when the dispatch JSON has a `prUrl`; skip the line when there is no PR) → `## TLDR` → `## Ticket description` → `---` + `linear url: <url>`.
- **review:** `gh pr view <prUrl> --json title,author,body,headRefName,baseRefName,url` (prUrl from `$AUTO_NEW_DAY_DATE_DIR/dispatch/review-$AUTO_NEW_DAY_WINDOW.json`); if a Linear ticket is linked (payload `linearUrl` or PR body), fetch it via `get_issue`, else ticket section = `n/a`. Shape: `# <repo>#<num>: <title>` → `author: <login>` on the line right under the title → `pr url:` / `branch:` lines → `## TLDR` → `## PR description` → `## Ticket description`.

**Author line goes directly under the `#` title in every brief** (plain `author: <login>`, no bullet), so it is visible in the pager's first lines without scrolling.

TLDR rules (both): 1-3 sentences OR 2-5 bullets, each line < 85 chars, no lead-in prose. own-work answers what breaks / where / what the fix looks like; review answers what changes / why / what to look for.

Open the pager below YOUR pane (capture your own pane id FIRST so concurrent peer windows don't stack their pagers in the operator's focused window):

```bash
B="$AUTO_NEW_DAY_DATE_DIR/dispatch/<KEY>.brief.md"
CLAUDE_PANE="$TMUX_PANE"
tmux split-window -t "$CLAUDE_PANE" -v -p 30 "zsh -lc \"export MDP_TARGET='$B'; fold -sw 85 '$B' | less -R\""
tmux select-pane -t "$CLAUDE_PANE"
```

`-t "$CLAUDE_PANE"` is required (without it tmux targets the client's active pane, and concurrent peers stack pagers in one window). `MDP_TARGET` is required so the pager's Colemak `M`-binding runs `mdp` on the original brief.md instead of less's `-` stdin marker (content is piped through `fold`).

## 2. Closing block: the last thing in the run-ending response, exactly once

Print the closing block from `~/.claude/skills/report/references/format.md`. Its layout lives in `format-example.md` next to it (`/report format` opens it; rendered copy: `format-example.pdf`). The own-work profile prints the own-work kind, the review profile prints the review kind. Do not restate or extend the shape here; this section only fills in dispatch values.

- In this file `$D` is `$AUTO_NEW_DAY_DATE_DIR/dispatch`; the printed block spells paths out.
- `Files:` names the item folder; drafts, briefs and context files in `$AUTO_NEW_DAY_DATE_DIR/dispatch/` get their full path.
- Runs never push on their own. A ready own-work run makes `## Your move` item 1 the push command (`git push "$(git remote get-url origin)" HEAD:<branch>`) or the PR to open.
- `Merge:` per format.md (`--named` when the item has several PRs).
- `## Feedback` has one row per comment this run handled (format.md). Still-open threads are counted by `Merge:`; one that needs the operator becomes a `## Your move` item.
- `Files:` carries the lazy-gaps result when the skill runs it, as in format-example.md (`saved 1 rule to <lazy file>`).
- Any other end-of-run step (a weekly-report line, a manifest) runs before the block; nothing prints after it.
- The full write-up goes in `$D/<KEY>.context.md`, never after the block. The item folder (`report-path.sh --dir <KEY>`, layout in `format.md`) holds the evidence: save every check with `~/.claude/skills/report/scripts/evidence.sh <KEY> <name> -- <command>` and point rows at it. The report skill's Stop hook saves the printed block there as `closing.md` and checks it; `closing-digest.sh <date>` shows every item's header, item 1 and `Merge:` on one screen.

## Resume note

On a resume (the dispatch-resume fast-path fired because a prior manifest exists), no commits landed this run: re-open the pager on the prior `artifacts.brief`, then print the closing block with header `no code changes` (own-work) or the prior verdict (review), and `resumed from <manifest>` on the `Checks:` line, with the manifest's full `~` path spelled out.
