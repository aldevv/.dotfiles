#!/usr/bin/env bash
# One screen for the whole morning: for each item's saved closing block
# (~/reports/<date>/[<status>/]<item>/closing.md, written by the report skill's
# closing-hook.py), print its header line, Your move item 1 and Merge line(s).
#
# Usage: closing-digest.sh [<YYYY-MM-DD>]   (default: today)
set -euo pipefail
root="$HOME/reports/${1:-$(date +%F)}"
mapfile -t files < <(find "$root" -name closing.md 2>/dev/null | sort)
[ ${#files[@]} -gt 0 ] || {
	echo "closing-digest: no saved blocks under $root"
	exit 0
}
for f in "${files[@]}"; do
	echo "## ${f#"$root"/}" | sed 's|/closing.md$||'
	grep -m1 '^\*\*' "$f" || true
	awk '/^## Your move/{m=1; next} m && /^1\. /{print; exit}' "$f"
	grep -E '^Merge( [^ ]+#[0-9]+)?:|^- (PR|Repo): ' "$f" || true
	echo
done
