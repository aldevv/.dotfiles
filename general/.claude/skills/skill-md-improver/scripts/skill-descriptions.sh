#!/usr/bin/env bash
# Print `name<TAB>description` for every installed skill, one line each, so the
# triggering and composition critics can check collisions without opening each SKILL.md.
#
# Usage: skill-descriptions.sh [extra-skills-dir ...]
#   Always scans ~/.claude/skills and ~/.dotfiles/general/.claude/skills (if present);
#   pass a project's .claude/skills to include it. Duplicate names print once.
set -euo pipefail

dirs=("$HOME/.claude/skills" "$HOME/.dotfiles/general/.claude/skills" "$@")
for d in "${dirs[@]}"; do
	[[ -d $d ]] || continue
	find -L "$d" -mindepth 2 -maxdepth 2 -name SKILL.md 2>/dev/null
done |
	xargs -r awk '
		FNR == 1 { name = ""; desc = ""; in_fm = ($0 == "---"); in_desc = 0; next }
		!in_fm { nextfile }
		$0 == "---" {
			if (name != "") { gsub(/[ \t]+/, " ", desc); print name "\t" desc }
			nextfile
		}
		/^name:/ { name = $0; sub(/^name:[ \t]*/, "", name); in_desc = 0; next }
		/^description:/ { desc = $0; sub(/^description:[ \t]*[>|]?-?[ \t]*/, "", desc); in_desc = 1; next }
		/^[A-Za-z_-]+:/ { in_desc = 0; next }
		in_desc { desc = desc " " $0 }
	' |
	sort -u -t$'\t' -k1,1
