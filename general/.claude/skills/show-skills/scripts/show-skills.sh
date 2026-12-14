#!/usr/bin/env bash
# Lists the personal-only skills in ~/skills/.claude/skills: name and the first sentence of each description.
dir="${1:-$HOME/skills/.claude/skills}"
[ -d "$dir" ] || { echo "no skills folder at $dir"; exit 1; }
for f in "$dir"/*/SKILL.md; do
  name=$(basename "$(dirname "$f")")
  desc=$(awk '/^---$/{n++; if (n==2) {if (block) print out; exit}; next}
    n==1 && /^description:/ {sub(/^description: */, ""); if ($0 !~ /^[>|]-?$/ && $0 != "") {print; exit}; block=1; next}
    block && /^[[:space:]]/ {sub(/^[[:space:]]+/, ""); out = out (out ? " " : "") $0; next}
    block {print out; exit}' "$f" \
    | sed -E "s/^['\"]//; s/['\"]$//; s/([.!?]) .*/\1/" | cut -c1-110)
  printf '%-22s %s\n' "$name" "$desc"
done
