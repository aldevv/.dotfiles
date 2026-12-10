#!/usr/bin/env bash
# PreToolUse hook for Bash `gh pr create`.
#
# Cross-machine glue. The actual reminder body lives in a machine-local
# skill named `pre-pr` (under ~/.claude/skills/pre-pr/). This hook just
# nudges Claude to invoke that skill before the PR, and exits quietly on
# machines that don't have the skill.
set -euo pipefail

[[ -d "$HOME/.claude/skills/pre-pr" ]] || exit 0

input=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$input")

# Match the command anywhere, so `cd repo && ...` compound commands are caught too.
grep -qE '(^|[[:space:];&|(])gh[[:space:]]+pr[[:space:]]+create([[:space:]]|$)' <<<"$cmd" || exit 0

jq -c -n --arg msg "Before running \`gh pr create\`: invoke the \`pre-pr\` skill (Skill tool, skill name \`pre-pr\`). It contains the machine-specific pre-PR checklist for this host. If \`pre-pr\` isn't in the available-skills list, no pre-PR steps are required on this machine." \
  '{hookSpecificOutput: {hookEventName: "PreToolUse", additionalContext: $msg}}'
