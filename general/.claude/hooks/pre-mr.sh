#!/usr/bin/env bash
# PreToolUse hook for Bash `glab mr create`.
#
# Cross-machine glue. The actual reminder body lives in a machine-local
# skill named `pre-mr` (under ~/.claude/skills/pre-mr/). This hook just
# nudges Claude to invoke that skill before the MR, and exits quietly on
# machines that don't have the skill.
set -euo pipefail

[[ -d "$HOME/.claude/skills/pre-mr" ]] || exit 0

input=$(cat)
cmd=$(jq -r '.tool_input.command // ""' <<<"$input")

# Match the command anywhere, so `cd repo && ...` compound commands are caught too.
grep -qE '(^|[[:space:];&|(])glab[[:space:]]+mr[[:space:]]+create([[:space:]]|$)' <<<"$cmd" || exit 0

jq -c -n --arg msg "Before running \`glab mr create\`: invoke the \`pre-mr\` skill (Skill tool, skill name \`pre-mr\`). It contains the machine-specific pre-MR checklist for this host. If \`pre-mr\` isn't in the available-skills list, no pre-MR steps are required on this machine." \
  '{hookSpecificOutput: {hookEventName: "PreToolUse", additionalContext: $msg}}'
