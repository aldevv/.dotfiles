#!/usr/bin/env bash
# Wire work-pre-push.sh into ~/.claude/settings.json (PreToolUse, Bash) once, back up the file first,
# add the tree to the gated roots, make the scripts executable, and rebuild the tree's repos catalog. Safe to rerun.
# $1 = tree to gate (default $WORK, else ~/work)
set -euo pipefail

tree=$(cd "${1:-${WORK:-$HOME/work}}" && pwd)
roots_file="${XDG_CONFIG_HOME:-$HOME/.config}/work-hooks/roots"

skill_dir="$HOME/.claude/skills/create-work-hooks"
hook="$skill_dir/scripts/work-pre-push.sh"
settings="$HOME/.claude/settings.json"

chmod +x "$skill_dir"/scripts/*.sh "$skill_dir"/scripts/*.py

# Add the hook entry only if no PreToolUse handler already points at it.
if jq -e --arg h "$hook" '[.hooks.PreToolUse[]?.hooks[]?.command] | index($h)' "$settings" >/dev/null; then
	echo "hook already wired in $settings"
else
	cp "$settings" "$settings.bak.$(date +%Y%m%d%H%M%S)"
	tmp=$(mktemp)
	jq --arg h "$hook" '.hooks.PreToolUse += [{"matcher": "Bash", "hooks": [{"type": "command", "command": $h}]}]' "$settings" >"$tmp"
	mv "$tmp" "$settings"
	echo "wired $hook into $settings"
fi

# First run seeds the default roots, so adding another tree doesn't drop $WORK.
if [[ ! -f "$roots_file" ]]; then
	mkdir -p "$(dirname "$roots_file")"
	printf '%s\n' "${WORK:-$HOME/work}" "$HOME/worktrees/work" >"$roots_file"
fi
grep -qxF "$tree" "$roots_file" || echo "$tree" >>"$roots_file"
echo "gated roots ($roots_file):"
sed 's/^/  /' "$roots_file"

mkdir -p "$tree/.claude/work-hooks"
python3 "$skill_dir/scripts/scan-repos.py" "$tree"
