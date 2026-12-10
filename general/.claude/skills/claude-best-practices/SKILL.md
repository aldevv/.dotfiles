---
name: claude-best-practices
description: "Autonomous audit of Claude setup against Anthropic's published guidance (Claude Code docs, Anthropic engineering posts, Agent Skills best practices, and the Claude Certified Architect Foundations and Professional curricula). Two targets. A folder: every Claude-related file in it (CLAUDE.md and CLAUDE.local.md files, rules, lazy/on-demand files, skills and their references, agents, commands, hooks, settings, MCP and plugin manifests) plus how they are laid out and when each loads. A flow: one skill, command or plugin entry and everything it calls. Agents map it, an expert judges it against a sourced rubric, verifiers check each finding, a PDF says what to change. Triggers on \"/claude-best-practices <folder|flow>\", \"audit my claude setup in <folder>\", \"evaluate <X> against claude best practices\", \"is my CLAUDE.md / skills / agent flow following best practices\". Never asks questions. Needs pandoc, Chrome/Chromium, poppler-utils. Not for a code diff (code-review) or one skill's wording (skill-creator)."
argument-hint: '[<folder> | <flow entry: skill name, /command, or path>] (none = current folder) [--roots <dir,dir>] [--history <dir>] [--out <dir>] [--no-open] [--quick|--full] [--refresh-rubric]'
---

# claude-best-practices

Audits a target and ends with an opened PDF report saying what to improve, change, or redesign. The target is either:

- **a folder** (any directory, e.g. `~/work`, a repo, `~/.claude`): everything Claude-related in it, its structure, and what loads when. See "Folder mode". **No argument means the current folder.**
- **a flow** (a skill, slash command, plugin entry, or a script that starts one): that flow and every skill, agent, hook, script and memory file it uses, **plus the folder it runs in** (usually the work folder or a folder inside it), audited as in folder mode. See Steps 1 to 3.

A path that is a directory and not a skill or plugin folder is a folder target; anything else is a flow.

**The yardstick is Anthropic's guidance only.** The rubric is built from fetched Anthropic sources: the Claude Code docs, the Anthropic engineering posts, the Agent Skills best practices, and the Claude Certified Architect (Foundations and Professional) exam guides and courses. The operator's own CLAUDE.md, rules and lazy files are part of what is audited, never the standard: a rule the sources don't back, or one they contradict, is a finding with a proposed rewrite. Never brief an agent that the target "must satisfy" one of the operator's rules, and never cite one as a rule ID.

**Only the operator's own files are judged.** `scripts/inventory.sh` tags every file `mine`, `others` or `managed` (see its header: untracked or gitignored files, files outside a git repo, and files whose every commit is the operator's are `mine`; a "managed ... DO NOT EDIT" header is `managed`; another author in the history is `others`). The user layer (`~/.claude`, `~/CLAUDE.md`) and plugins the operator authors are `mine` too. Files by others still count as context (they load, they take space, the operator's files may conflict with them), but no finding may target them and no fix may edit them: a problem that lives only in someone else's file is out of scope. When the operator's file conflicts with one, the finding and the fix go on the operator's side. The report ends with one line: `Not judged: <n> files owned by others, <m> managed` from the inventory summary.

**Autonomous contract. Never call AskUserQuestion and never stop for confirmation. Resolve every ambiguity with the defaults below and record each default you took in `run.md`. The target is read-only: never run it, never edit it, never run its scripts that have side effects.

## Agents

Defined in `~/.claude/agents/`: `flow-cartographer`, `claude-best-practices-expert`, `flow-eval-reporter`. If a name is not in this session's agent list (agents register at session start), spawn `general-purpose` with the prompt starting `First read ~/.claude/agents/<name>.md. You ARE that agent.` and pass the model from that file's frontmatter. Models: opus for the expert (judgment), sonnet for mapping, verifying and reporting.

**Run agents in parallel, never in a serial chain.** Most of a run's wall time used to be one expert walking every batch over SendMessage while everything else waited. Spawn one expert instance per batch group, all in one message, and start each batch's verifier the moment its findings land. Each instance only needs the rubric and its own slice of files, so splitting costs no finding quality; the final cross-cutting instance reads the other batches' findings to catch what spans them.

**Who writes which file.** The harness may refuse a subagent's Write of a findings or report file ("Subagents should return findings as text"). Never ask an agent to route around that. Rule for this skill: the cartographer writes `guide.md` and the expert writes `rubric.md` / `rubric-base.md`; findings, verdicts and the report come back as the agent's final reply text and the orchestrator saves them. To save a long reply without retyping it, extract it from the agent's transcript (it also finds text sent with SendMessage):

```bash
~/.claude/skills/claude-best-practices/scripts/agent-messages.py <agent-name> "## Batch <k>" \
  | sed -n '/^## Batch <k>/,$p' > <out>/findings-<k>.md
```

Tell each agent to start its reply with the `## Batch <k>: ...` header and give instances distinct names (`batch-1` ... `batch-4`, `verify-1` ...) so the extraction finds the right transcript.

## Step 0: resolve inputs

- `X`: the argument. None: the target is the current folder. A directory that is not itself a skill or plugin folder is a **folder target** (go to "Folder mode" after this step). Otherwise find the flow's entry file: a skill dir under `~/.claude/skills/`, a project `.claude/skills/`, a plugin under `~/marketplaces/*/skills/` or `~/.claude/plugins/cache/`, a command, or a path.
- Run folder (flow targets only): the folder the flow runs in. Take it from the flow itself (a `working_root`, a `cd`, the cwd its launcher or timer uses); else the current folder. Its Claude files (folder mode areas, scoped to what loads for runs started there) join the roots, and they become extra batches after the flow batches. Record the folder and how it was found in `run.md`.
- `--roots`: dirs the cartographer must trace. Default: the entry's plugin or skill dir, plus every skill, script, and agent the entry names, plus the CLAUDE.md files on the entry's cwd ancestor walk, `~/CLAUDE.md`, `~/.claude/rules/`, and lazy dirs those CLAUDE.md files index.
- `--history`: run logs/state of past runs. Default: look for a state/log dir the flow's own files name (grep for `state_dir`, `.log`, `STATE`). None found: skip history.
- Inventory (folder targets, and the run folder of a flow): run `scripts/inventory.sh` now (seconds; one `git log` per repo), see "Folder mode" step 1. Everything below sizes itself from it.
- `--quick` / `--full`: run size. Default: count distinct files (unique hashes) and lines in `inventory-mine.tsv` for folder targets, or under the roots for flows; 10 files or fewer and 2,000 lines or fewer is quick, anything bigger is full. See "Quick mode" below.
- Base rubric: `~/.local/share/claude-best-practices/rubric-base.md`, a general rubric (no flow-specific weighting) with its fetch date on line 3. Reuse it when it is under 30 days old; rebuild it when older, missing, or `--refresh-rubric` was passed.
- `--out`: default `<folder>/.claude-best-practices/<YYYY-MM-DD>/`, where `<folder>` is the folder target or the flow's run folder. Create it. Write `run.md` there with inputs, defaults taken, and a phase log with a timestamp per phase (spawn, each batch saved, each verdict saved, report).

## Step 1: map and rubric (parallel, background)

Spawn what applies in one message, `run_in_background: true`, named so you can message them:

1. `cartographer` (flow-cartographer): entry, roots, history, output `<out>/guide.md`. Tell it to sample history, never read multi-hundred-MB dirs wholesale, and run read-only commands only. Skip it in quick mode.
2. `expert` (claude-best-practices-expert), rubric only, no findings. Stale or missing base: rebuild `rubric-base.md` first (general, no weighting). Flow target: write a short flow-specific addendum (`A<n>` rules, sourced the same way) to `<out>/rubric.md` under a line that includes the base by path; describe X's shape in two lines (attended or unattended, single agent or orchestrator-worker) so the addendum weights it. Folder target with a fresh base: spawn no rubric agent; write `<out>/rubric.md` yourself as one line that includes the base by path (the base already covers folder layouts).

If one fails, retry it once with the failure in the prompt; a second failure goes in `run.md` and the run continues with what exists (no rubric means stop: write the reason to `run.md` and the PDF).

## Folder mode

Same agents, verifiers, report and PDF; only the map and the batches differ.

1. **Inventory first, in code.** Run `~/.claude/skills/claude-best-practices/scripts/inventory.sh <folder>` to `<out>/inventory.tsv`, `--mine` to `<out>/inventory-mine.tsv`, and `--summary` to `<out>/inventory-summary.txt`. Each row is `kind, lines, content hash, owner, path`; the agents judge only `inventory-mine.tsv` rows plus the user layer; identical hashes are copies of one file (synced skills, per-repo boilerplate), so judge one copy and count the rest. Never read a folder's files without this list.
2. **Map** (cartographer, background, full mode only) writes `<out>/guide.md` with: the layout (which folders hold which kinds, shared vs per-repo, copies and their source of truth); the load map (what loads when Claude starts in each kind of subfolder: ancestor CLAUDE.md walk, `~/.claude` and user memory, path-scoped rules and their globs, lazy files and their triggers, skill descriptions, hooks and when they fire); the always-loaded size per typical starting folder; and contradictions and duplicates between files. No per-area sections: the area experts read their own files. Only batch 4 and `before.md` wait for the guide.
3. **Area batches start as soon as the rubric exists**, without waiting for the guide. Spawn, in one message, one expert instance per group that has `mine` rows (skip empty groups):
   - `batch-1`: (a) always-loaded memory (CLAUDE.md files, size, emphasis, what belongs elsewhere) and (b) on-demand memory (rules with path scopes, lazy files, their triggers and whether they fire). Kinds `memory`, `rule`, `lazy`.
   - `batch-2`: (c) skills (descriptions as triggers, overlaps, size, references and scripts, progressive disclosure) and (d) agents and commands (briefs, tool access, model choice). Kinds `skill`, `skill-file`, `agent`, `command`.
   - `batch-3`: (e) hooks, settings, permissions, MCP and plugins: what is deterministic in code vs left to the model, guardrails. Kinds `hook`, `settings`, `mcp`, `plugin`, `other`.

   Brief:
   > Batch k: <areas>. Rubric: `<out>/rubric.md` and the base it includes. Your files: `<out>/inventory-mine.tsv` rows of kinds <kinds>, plus user-layer files of those kinds; one copy per hash. `<out>/inventory.tsv` rows owned by `others` or `managed` are context only, never targets. Read budget: read every distinct file when there are 25 or fewer; above that, read the 10 largest plus a spread of typical ones, grep the rest for the patterns you found, and name what you sampled. A finding on a pattern names every affected file from the inventory. Number findings F<k>01 upward. Reply with the findings as text starting `## Batch k: <areas>`; write no files.
4. **Verify each batch as it lands** (Step 3), while the other batches still run.
5. **Batch 4, cross-cutting**, once `guide.md` and batches 1 to 3 are saved: one expert instance (`batch-4`) judges (f) structure across the folder (layering global, shared, per-repo; duplication and drift between copies; naming; discoverability) and (g) the cross-cutting pass, ending with `## Target layout` (a short tree of where each kind of file should live). Give it the guide and the `findings-*.md` paths: reference earlier F-IDs instead of repeating them, list duplicates across batches as `Merge: F105 = F203`, number new findings F401 upward. Verify it like the others.
6. Steps 4 to 6 run unchanged. In the report, group findings by area and name the file to edit in each fix.

## Quick mode (small targets)

Same contract and output, fewer agents and round trips:
- No cartographer: the expert reads the roots itself; `guide.md` is skipped.
- One expert instance gets one brief: rubric job if needed (addendum, or base rebuild if stale) plus findings for the whole target plus `## Target architecture` (flows) or `## Target layout` (folders), as `## Batch 1: ...`.
- One verifier for all findings (Step 3 brief unchanged).
- No reporter: the orchestrator writes `report.md` from findings and verdicts (verdict line first, a findings table with Sev, Status, Evidence, then the fix order), then runs Step 4's PDF commands.

## Step 2: flow batches (parallel)

Read `guide.md`. Split it into batches of 2-4 consecutive `### S<n>` steps (memory/context and observed-runs sections are their own batches). Typical batches: entry and setup, discovery to dispatch, worker intake, the worker chain, close and state, side loops and hooks, **memory layout** (CLAUDE.md, rules, lazy/on-demand files: always ask for size, contradictions, emphasis inflation and a concrete migration to path-scoped rules or skills), run history and open questions. Group them into at most 4 expert instances (`batch-1` ... `batch-4`), spawned in one message, background. A run folder adds its folder-mode area batches (above) to the same message. Brief per instance:

> Batch k: <steps>. Rubric: `<out>/rubric.md`. Guide lines <a-b>. Orchestrator notes: <how these steps connect to the rest of the flow, the HUMAN-GATEs and real-run evidence in them, the questions you want judged>. Read the cited files, judge against the rubric, number findings F<k>01 upward, reply with findings as text starting `## Batch k: ...`; write no files.

Point instances at guide line ranges rather than pasting steps. Your notes are where the orchestrating happens: name what to judge so instances don't drift into each other's steps. Save each reply with `agent-messages.py` when its notification arrives and verify it right away (Step 3).

Final batch, once all others are saved: one instance (`batch-5`) does the cross-cutting pass on the whole flow: the overall shape (workflow vs agent, interactive vs headless), packaging, the remaining human gates (necessary vs removable), self-measurement, and change safety. Give it the guide and the `findings-*.md` paths so it references earlier F-IDs instead of repeating them and lists duplicates as `Merge: F105 = F203`. Ask for a `## Target architecture` section with one simple mermaid flowchart.

## Step 3: verify every batch as it lands (pipelined)

When a batch's findings are saved, spawn its verifier right away, `general-purpose`, model sonnet, background, named `verify-<k>` (a batch with more than 12 findings gets two verifiers splitting the range). Brief:

> Independent verifier; assume each finding might be wrong. Verify ONLY F<a>-F<b> in `<out>/findings-<k>.md` against `<out>/rubric.md`. REJECT any finding whose fix edits a file `<out>/inventory.tsv` tags `others` or `managed`: open every cited file:line and confirm the quote and claim; check counts and behavior with read-only commands (never run the flow or edit files); confirm the cited rules support it; judge whether severity is inflated. Reply with ONLY one line per finding: `F<n> | CONFIRMED/DOWNGRADED/REJECTED | reproduced/cited/traced/inferred | <severity after check> | <max 25 words>`.

Save each reply to `<out>/verdicts-<k>.md`. Once every batch is verified, concatenate in batch order into `<out>/findings.md` and `<out>/verdicts.md`. Each kept finding records its evidence level (the stronger of the expert's and the verifier's) and a `checked:` pointer taken from the verifier's line. A REJECTED finding is dropped; a DOWNGRADED one takes the verifier's severity and correction. When two verifiers, or a verifier and the expert, disagree on a fact (a count, whether a line exists), check it yourself with one read-only command and write the settled value into the verdict line; never average.

## Step 4: report and PDF

Spawn `reporter` (flow-eval-reporter), background, with guide, rubric, findings, verdicts, and the `Merge:` lines. Tell it to return the full report markdown as its final reply, starting with the `# ` title line. While it writes, do Step 5 yourself (it needs only the guide, inventory summary, findings and verdicts). Then save the report with `agent-messages.py reporter "# " | sed -n '/^# /,$p' > <out>/report.md` and run:

```bash
~/.claude/skills/claude-best-practices/scripts/md-to-pdf.sh <out>/report.md --open
```

Skip `--open` when `--no-open` was passed. Read the first page back (`pdftoppm -png -r 60 -f 1 -l 1`) and check it rendered (tables, diagrams). A diagram that failed to render is fine; an empty or error page is not: fix and re-render.

## Step 5: before and after (while the reporter runs)

Write two files next to the report, both short and human-readable:
- `before.md`: the shape today. From `guide.md` and the inventory summary: the layout tree, per-kind file and line counts, the always-loaded size per starting folder, and the main problems by area (one line each, with finding IDs). If an earlier `<folder>/.claude-best-practices/<date>/` exists, end with `## Since <date>`: what changed between its `inventory-summary.txt` and today's (counts and always-loaded sizes) and which of its findings no longer show up.
- `after.md`: the shape the report recommends. The target layout tree, where each kind of file moves, the expected always-loaded size, and the fix order, each step naming the files it touches and its finding IDs.

The next run's `before.md` is the real after, so the dated folders read as a history.

## Step 6: close

Reply with: PDF path, the `before.md` and `after.md` paths, finding counts per category (redesign / change / improve), how many findings verification dropped, and the top 3 recommendations in one line each. Append the same to `run.md`.

## Running it unattended

From cron/systemd, in a tmux session so background agents and notifications work:

```bash
tmux new-session -d -s "claude-best-practices-$(date +%F)" -c "<an already-trusted dir, e.g. the flow's repo>" \
  "claude --dangerously-skip-permissions '/claude-best-practices <X> --no-open'"
```

Never start it in `$HOME`: home-folder trust lasts one session only, so an unattended interactive claude there sits on the trust dialog.
