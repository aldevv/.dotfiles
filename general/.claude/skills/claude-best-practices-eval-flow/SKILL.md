---
name: claude-best-practices-eval-flow
description: Autonomous best-practices audit of an agent flow X (a skill, a plugin's skill chain, a slash command, a sweep) against Anthropic's published guidance. A cartographer agent maps every step, a Claude best-practices expert judges each step against a rubric it builds from live Anthropic sources, verifiers check every finding, and a reporter writes an operator report that opens as a PDF. Triggers on "/claude-best-practices-eval-flow <X>", "evaluate the X flow against claude best practices", "audit my X skill flow", "is my agent flow following best practices". Runs end to end without asking questions. Needs pandoc, Chrome or Chromium, and poppler-utils for the PDF. Not for reviewing a code diff (use code-review) or a single skill's wording (use skill-creator).
argument-hint: '<flow entry: skill name, /command, or path> [--roots <dir,dir>] [--history <dir>] [--out <dir>] [--no-open] [--quick|--full] [--refresh-rubric]'
---

# claude-best-practices-eval-flow

Evaluates flow X and ends with an opened PDF report saying what to improve, change, or redesign, including its skills, CLAUDE.md, rules, and on-demand (lazy) memory files.

**The operator's rules are under audit, never the standard.** The only yardstick is the rubric, built from Anthropic's docs. `~/.claude/rules/*.md`, CLAUDE.md and lazy files the flow loads are part of X: a rule the docs don't back, or one they contradict, is a finding with a proposed rewrite of that rule. Never brief an agent that the flow "must satisfy" one of the operator's rules, and never cite one as a rule ID.

**Autonomous contract.** Never call AskUserQuestion and never stop for confirmation. Resolve every ambiguity with the defaults below and record each default you took in `run.md`. The flow under audit is read-only: never run it, never edit it, never run its scripts that have side effects.

## Agents

Defined in `~/.claude/agents/`: `flow-cartographer`, `claude-best-practices-expert`, `flow-eval-reporter`. If a name is not in this session's agent list (agents register at session start), spawn `general-purpose` with the prompt starting `First read ~/.claude/agents/<name>.md. You ARE that agent.` and pass the model from that file's frontmatter.

**Who writes which file.** The harness may refuse a subagent's Write of a findings or report file ("Subagents should return findings as text"). Never ask an agent to route around that. Rule for this skill: the cartographer writes `guide.md` and the expert writes `rubric.md` (both allowed so far); findings, verdicts and the report come back as text and the orchestrator saves them. To save a long agent message without retyping it, extract it from the agent's transcript:

```bash
~/.claude/skills/claude-best-practices-eval-flow/scripts/agent-messages.py <agent-name> "## Batch <k>" \
  | sed -n '/^## Batch <k>/,$p' >> <out>/findings.md
```

That only works when the agent sends its text with SendMessage, so tell it to start each batch with a `## Batch <k>: ...` header. Idle notifications from a teammate arrive late and describe its previous batch; ignore them and wait for the message that carries the next header.

## Step 0: resolve inputs

- `X`: the argument. Find its entry file: a skill dir under `~/.claude/skills/`, a project `.claude/skills/`, a plugin under `~/marketplaces/*/skills/` or `~/.claude/plugins/cache/`, a command, or a path. Missing argument: stop with a one-line usage error (the only allowed stop).
- `--roots`: dirs the cartographer must trace. Default: the entry's plugin or skill dir, plus every skill, script, and agent the entry names, plus the CLAUDE.md files on the entry's cwd ancestor walk, `~/CLAUDE.md`, `~/.claude/rules/`, and lazy dirs those CLAUDE.md files index.
- `--history`: run logs/state of past runs. Default: look for a state/log dir the flow's own files name (grep for `state_dir`, `.log`, `STATE`). None found: skip history.
- `--quick` / `--full`: run size. Default: count the files and lines under the roots; 6 files or fewer and 1,500 lines or fewer is quick, anything bigger is full. See "Quick mode" below.
- Base rubric: `~/.local/share/flow-evals/rubric-base.md`, a general rubric (no flow-specific weighting) with its fetch date on line 3. Reuse it when it is under 30 days old; rebuild it when older, missing, or `--refresh-rubric` was passed.
- `--out`: default `~/.local/share/flow-evals/<slug-of-X>/<YYYY-MM-DD>/`. Create it. Write `run.md` there with inputs, defaults taken, and a phase log you append to as you go.

## Step 1: map and baseline (parallel, background)

Spawn both in one message, `run_in_background: true`, named so you can message them:

1. `cartographer` (flow-cartographer): entry, roots, history, output `<out>/guide.md`. Tell it to sample history, never read multi-hundred-MB dirs wholesale, and run read-only commands only.
2. `expert` (claude-best-practices-expert): when the base rubric is fresh, tell it to read `rubric-base.md` and write only a short flow-specific addendum (`A<n>` rules, sourced the same way) to `<out>/rubric.md`, under a line that includes the base by path. When it is stale or missing, have it rebuild `rubric-base.md` first (general, no weighting), then write the addendum. Describe X's shape in two lines (attended or unattended, single agent or orchestrator-worker) so the addendum weights it.

Wait for both notifications. If one fails, retry it once with the failure in the prompt; a second failure goes in `run.md` and the run continues with what exists (no rubric means stop: write the reason to `run.md` and the PDF).

## Quick mode (small flows)

Same contract and output, fewer agents and round trips:
- No cartographer: the expert reads the roots itself; `guide.md` is skipped.
- The expert gets one message: addendum (or base rebuild if stale) plus findings for the whole flow plus `## Target architecture`, as `## Batch 1: ...`.
- One verifier for all findings (Step 3 brief unchanged).
- No reporter: the orchestrator writes `report.md` from findings and verdicts (verdict line first, a findings table with Sev, Status, Evidence, then the fix order), then runs Step 4's PDF commands.

## Step 2: walk the expert through every step

Read `guide.md`. Split it into batches of 2-4 consecutive `### S<n>` steps (memory/context and observed-runs sections are their own batches). For each batch, in order, `SendMessage` to `expert`:

> Batch k/N: <steps>. Guide lines <a-b>. Orchestrator notes: <how this batch connects to the last, the HUMAN-GATEs and real-run evidence in it, the questions you want judged>. Read the cited files, judge against your rubric, return findings as text starting with `## Batch k: ...`, continuing at F<next>.

Point the expert at guide line ranges rather than pasting steps. Your notes are where the orchestrating happens: name what to judge and which earlier F-IDs to reference instead of repeating. Typical batches: entry and setup, discovery to dispatch, worker intake, the worker chain, close and state, side loops and hooks, **memory layout** (CLAUDE.md, rules, lazy/on-demand files: always ask for size, contradictions, emphasis inflation and a concrete migration to path-scoped rules or skills), run history and open questions. Save each batch with `agent-messages.py` before sending the next.

Final batch: a cross-cutting pass on the whole flow: the overall shape (workflow vs agent, interactive vs headless), packaging, the remaining human gates (necessary vs removable), self-measurement, and change safety. Ask for a `## Target architecture` section with one simple mermaid flowchart.

## Step 3: verify every finding (parallel)

Split `findings.md` into up to 4 groups. Spawn one `general-purpose` verifier per group (model sonnet, in one message). Brief:

> Independent verifier; assume each finding might be wrong. Verify ONLY F<a>-F<b> in `<out>/findings.md` against `<out>/rubric.md`: open every cited file:line and confirm the quote and claim; check counts and behavior with read-only commands (never run the flow or edit files); confirm the cited rules support it; judge whether severity is inflated. Reply with ONLY one line per finding: `F<n> | CONFIRMED/DOWNGRADED/REJECTED | reproduced/cited/traced/inferred | <severity after check> | <max 25 words>`.

Save the replies, in F order, to `<out>/verdicts.md`. Each kept finding records its evidence level (the stronger of the expert's and the verifier's) and a `checked:` pointer taken from the verifier's line. A REJECTED finding is dropped; a DOWNGRADED one takes the verifier's severity and correction. When two verifiers, or a verifier and the expert, disagree on a fact (a count, whether a line exists), check it yourself with one read-only command and write the settled value into the verdict line; never average.

## Step 4: report and PDF

Spawn `reporter` (flow-eval-reporter) with guide, rubric, findings, verdicts. Tell it to return the full report markdown via SendMessage to the orchestrator, starting with the `# ` title line, then save it with `agent-messages.py reporter "# " > <out>/report.md`. Then:

```bash
~/.claude/skills/claude-best-practices-eval-flow/scripts/md-to-pdf.sh <out>/report.md --open
```

Skip `--open` when `--no-open` was passed. Read the first page back (`pdftoppm -png -r 60 -f 1 -l 1`) and check it rendered (tables, diagrams). A diagram that failed to render is fine; an empty or error page is not: fix and re-render.

## Step 5: close

Reply with: PDF path, finding counts per category (redesign / change / improve), how many findings verification dropped, and the top 3 recommendations in one line each. Append the same to `run.md`.

## Running it unattended

From cron/systemd, in a tmux session so background agents and notifications work:

```bash
tmux new-session -d -s "flow-eval-$(date +%F)" -c "<an already-trusted dir, e.g. the flow's repo>" \
  "claude --dangerously-skip-permissions '/claude-best-practices-eval-flow <X> --no-open'"
```

Never start it in `$HOME`: home-folder trust lasts one session only, so an unattended interactive claude there sits on the trust dialog.
