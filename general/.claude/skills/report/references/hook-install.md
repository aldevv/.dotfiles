# Hook install (Round 4 detail)

When to read this: at Round 4 of the `hunk` workflow, ONLY when `$HOME/.cache/hunk/state.json` is missing (one-time prompt). If the state file exists, skip Round 4 entirely without reading this.

## The prompt

Ask once via `AskUserQuestion`:

Question: "Install a PreToolUse hook that auto-runs `hunk` right before any `gh pr create` or `glab mr create`? Hunk opens in a new tmux window and the parent Claude session fills it with review comments for any complex flows in the diff (or clears the placeholder if there's nothing complex)."

Options:
1. **Yes, install it** — symlink the script + register two matchers in settings.json
2. **No, skip** — record the decision so we don't ask again
3. **Ask me later** — do NOT write state; re-asks next run

## On "Yes"

Fire these two in parallel:

```bash
mkdir -p "$HOME/.claude/hooks" && \
  ln -sf "$HOME/.claude/skills/report/scripts/hunk-pre-pr.sh" \
         "$HOME/.claude/hooks/hunk-pre-pr.sh"
```

```bash
mkdir -p "$HOME/.cache/hunk" && \
  printf '{"hookInstalled": true, "promptedAt": "%s"}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  > "$HOME/.cache/hunk/state.json"
```

Then add the hook to `$HOME/.dotfiles/general/.claude/my-settings.json` (cross-machine) and apply it with `~/.claude/skills/sync-dotfiles/scripts/apply-my-settings.sh`. A hook `matcher` matches the tool name only: `Bash(gh pr create:*)` in `matcher` never fires. The script already checks the command itself (it only acts on `gh pr create` / `glab mr create`), so append it to the existing `"matcher": "Bash"` block:

```json
{"type": "command", "command": "$HOME/.claude/hooks/hunk-pre-pr.sh", "timeout": 30}
```

If there's no `Bash` block yet, add `{"matcher": "Bash", "hooks": [<the entry above>]}` under `hooks.PreToolUse`.

## On "No"

```bash
mkdir -p "$HOME/.cache/hunk" && \
  printf '{"hookDeclined": true, "promptedAt": "%s"}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  > "$HOME/.cache/hunk/state.json"
```

## On "Ask me later"

Do not write state. The next `/report` invocation will ask again.
