#!/usr/bin/env bash
# Open the closing-block example (references/format-example.md) for reading.
# nvim/less: inside tmux it opens in a pane to the right of the caller's pane;
# outside tmux it opens in the current terminal. pdf: renders the markdown the
# way it displays (headings, tables, glyphs) and opens it in a PDF viewer.
# Default viewer: nvim when installed, else less.
#
# Usage: show-format.sh [nvim|less|pdf]
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
FILE="$DIR/../references/format-example.md"
[ -f "$FILE" ] || {
	echo "show-format: missing $FILE" >&2
	exit 1
}

# Render to HTML with pandoc, print with headless Chrome, open in a local viewer.
# Output goes under ~/Documents: snap browsers can't read /tmp or dot dirs.
open_pdf() {
	local out_dir="${XDG_DOCUMENTS_DIR:-$HOME/Documents}" chrome viewer
	WORK=$(mktemp -d)
	trap 'rm -rf "$WORK"' EXIT
	chrome=$(command -v google-chrome || command -v chromium || command -v chromium-browser || true)
	command -v pandoc >/dev/null && [ -n "$chrome" ] || {
		echo "show-format: pdf needs pandoc and chrome/chromium" >&2
		exit 1
	}
	mkdir -p "$out_dir"
	python3 "$DIR/render-format-pdf.py" "$FILE" "$WORK/fmt.md"
	pandoc "$WORK/fmt.md" -f markdown+hard_line_breaks -s --metadata pagetitle="Closing block" \
		-c "$DIR/format-example.css" --embed-resources -o "$WORK/fmt.html"
	"$chrome" --headless=new --disable-gpu --no-pdf-header-footer \
		--print-to-pdf="$out_dir/closing-format-example.pdf" "file://$WORK/fmt.html" 2>/dev/null
	viewer=$(command -v zathura || command -v evince || command -v okular || command -v xdg-open)
	setsid -f "$viewer" "$out_dir/closing-format-example.pdf" >/dev/null 2>&1
	echo "show-format: opened $out_dir/closing-format-example.pdf in $(basename "$viewer")"
}

viewer=${1:-}
viewer=${viewer#--}
[ -n "$viewer" ] || { command -v nvim >/dev/null && viewer=nvim || viewer=less; }
case "$viewer" in
nvim) cmd="nvim -R -c 'setlocal ft=markdown wrap linebreak' '$FILE'" ;;
less) cmd="less -R '$FILE'" ;;
pdf)
	open_pdf
	exit 0
	;;
*)
	echo "usage: show-format.sh [nvim|less|pdf]" >&2
	exit 2
	;;
esac
if [ -n "${TMUX:-}" ]; then
	tmux split-window -h -l 50% ${TMUX_PANE:+-t "$TMUX_PANE"} "$cmd"
	echo "show-format: opened $FILE in $viewer (pane to the right)"
else
	eval "exec $cmd"
fi
