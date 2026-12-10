#!/usr/bin/env bash
# Open the closing block a run printed (the same report shown in Claude) in mdp,
# or with pdf, render it to closing.pdf next to it and open that instead (no mdp).
#
# Usage: open-report.sh [pdf] [<ticket-slug> | <path>]
#   no arg: the newest block for the ticket in the current git branch, else the newest
#   closing.md under ~/reports.
set -euo pipefail

pdf=""
[[ ${1:-} == pdf || ${1:-} == --pdf ]] && pdf=1 && shift
arg=${1:-}
file=""
if [[ -n $arg && -f $arg ]]; then
	file=$arg
elif [[ -n $arg && -d $arg ]]; then
	file="$arg/closing.md"
else
	explicit=$arg
	if [[ -z $arg ]]; then
		branch=$(git branch --show-current 2>/dev/null || true)
		[[ $branch =~ ^([A-Za-z]+-[0-9]+) ]] && arg=${BASH_REMATCH[1]^^}
	fi
	# newest closing.md for that item (any day), else (no explicit arg) the newest overall
	newest() { find "$HOME/reports" -path "$1" -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2-; }
	[[ -n $arg ]] && file=$(newest "*/$arg*/closing.md")
	[[ -z $file && -z $explicit ]] && file=$(newest "*/closing.md")
fi

[[ -n $file && -f $file ]] || {
	echo "open-report: no saved closing block found${arg:+ for $arg}" >&2
	exit 1
}
if [[ -z $pdf ]]; then
	setsid -f mdp --no-edit "$file" >/dev/null 2>&1
	echo "open-report: $file"
	exit 0
fi

# Same look as the closing-format PDF: the block inside one boxed .term div.
dir="$(cd "$(dirname "$0")" && pwd)"
chrome=$(command -v google-chrome || command -v chromium || command -v chromium-browser || true)
command -v pandoc >/dev/null && [[ -n $chrome ]] || {
	echo "open-report: pdf needs pandoc and chrome/chromium" >&2
	exit 1
}
out="${file%.md}.pdf"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Box the block, and escape <text> outside code spans so the HTML step keeps it.
python3 -I - "$file" "$work/c.md" <<'PY'
import re, sys
s = re.sub(r"^## ", "### ", open(sys.argv[1]).read(), flags=re.M)
parts = re.split(r"(`[^`\n]*`)", s)
for i in range(0, len(parts), 2):
    parts[i] = re.sub(r"<([^>\n]*)>", r"&lt;\1&gt;", parts[i])
open(sys.argv[2], "w").write("::: {.term}\n\n" + "".join(parts) + "\n\n:::\n")
PY
pandoc "$work/c.md" -s --metadata pagetitle="Closing block" -c "$dir/format-example.css" \
	--embed-resources -o "$work/c.html"
"$chrome" --headless=new --disable-gpu --no-pdf-header-footer --print-to-pdf="$out" "file://$work/c.html" 2>/dev/null
viewer=$(command -v zathura || command -v evince || command -v okular || echo xdg-open)
setsid -f "$viewer" "$out" >/dev/null 2>&1
echo "open-report: $out"
