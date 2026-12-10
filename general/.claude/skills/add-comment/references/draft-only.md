# Draft-only path (dispatch and unattended runs)

Use this when SKILL.md's draft-only mode applies. Nothing posts, nothing reacts, nothing resolves. The steps:

1. Route (reply, new line comment, top-level) per SKILL.md "Routing". Drop bot targets.
2. Check the target is still open (`gh pr view <N> --json state,mergedAt` / `glab mr view <IID> --output json | jq -r .state`). Merged: stop and return "target merged" to the caller with no draft.
3. Read the code (and, for a reply, the original comment, its author and date).
4. Draft, then run the `humanize` skill on the drafts. No drafts, no humanize.
5. Write ONE draft file with a block per comment, shape in `draft-file-format.md`.
6. Open it with `~/.claude/skills/qa/scripts/open-qa-pane.sh <file>`. Exit `3` (no tmux, no terminal): do not fall back to `AskUserQuestion` in an unattended run, return the file path instead.
7. Return the draft file path to the caller. Skip the fact-check unless a draft states a specific code claim, in which case one subagent per claim as in the interactive workflow.

Not in this path: the post recipes, `record_example.py`, the browser open, the all-"done." shortcut, direct dictation, `AskUserQuestion`. The operator's later "post" ends draft-only mode for that batch; then read `post.md`.
