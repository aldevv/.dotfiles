#!/usr/bin/env bash
# Open the closing-block example (references/format-example.md) for reading.
# nvim/less: inside tmux it opens in a pane to the right of the caller's pane;
# outside tmux it opens in the current terminal. pdf: rebuilds the tracked
# references/format-example.pdf when the example changed, then opens it.
# build: only the rebuild, no viewer (the format-pdf-refresh hook runs this).
# Default viewer: nvim when installed, else less.
#
# Usage: show-format.sh [nvim|less|pdf|build]
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
FILE="$DIR/../references/format-example.md"
[ -f "$FILE" ] || {
	echo "show-format: missing $FILE" >&2
	exit 1
}

PDF="$DIR/../references/format-example.pdf"

# Rebuild the PDF when the example, its CSS or the renderer is newer than it:
# pandoc to HTML, then headless Chrome prints the HTML to PDF.
build_pdf() {
	local chrome
	[ "$PDF" -nt "$FILE" ] && [ "$PDF" -nt "$DIR/format-example.css" ] &&
		[ "$PDF" -nt "$DIR/render-format-pdf.py" ] && return 0
	chrome=$(command -v google-chrome || command -v chromium || command -v chromium-browser || true)
	if ! command -v pandoc >/dev/null || [ -z "$chrome" ]; then
		[ -f "$PDF" ] || {
			echo "show-format: pdf needs pandoc and chrome/chromium" >&2
			exit 1
		}
		echo "show-format: no pandoc/chrome here, using the committed PDF as is" >&2
		return 0
	fi
	WORK=$(mktemp -d)
	trap 'rm -rf "$WORK"' EXIT
	python3 "$DIR/render-format-pdf.py" "$FILE" "$WORK/fmt.md"
	pandoc "$WORK/fmt.md" -f markdown+hard_line_breaks -s --metadata pagetitle="Closing block" \
		-c "$DIR/format-example.css" --embed-resources -o "$WORK/fmt.html"
	"$chrome" --headless=new --disable-gpu --no-pdf-header-footer \
		--print-to-pdf="$PDF" "file://$WORK/fmt.html" 2>/dev/null
	echo "show-format: rebuilt $PDF"
}

# Open in a local PDF viewer. xdg-open may hand off to a snap browser that
# can't read dot dirs, so that fallback gets a copy under ~/Documents.
open_pdf() {
	local viewer target=$PDF
	viewer=$(command -v zathura || command -v evince || command -v okular || true)
	if [ -z "$viewer" ]; then
		viewer=xdg-open
		target="${XDG_DOCUMENTS_DIR:-$HOME/Documents}/closing-format-example.pdf"
		mkdir -p "$(dirname "$target")" && cp "$PDF" "$target"
	fi
	setsid -f "$viewer" "$target" >/dev/null 2>&1
	echo "show-format: opened $target in $(basename "$viewer")"
}

viewer=${1:-}
viewer=${viewer#--}
[ -n "$viewer" ] || { command -v nvim >/dev/null && viewer=nvim || viewer=less; }
case "$viewer" in
nvim) cmd="nvim -R -c 'setlocal ft=markdown wrap linebreak' '$FILE'" ;;
less) cmd="less -R '$FILE'" ;;
pdf)
	build_pdf
	open_pdf
	exit 0
	;;
build)
	build_pdf
	exit 0
	;;
*)
	echo "usage: show-format.sh [nvim|less|pdf|build]" >&2
	exit 2
	;;
esac
if [ -n "${TMUX:-}" ]; then
	tmux split-window -h -l 50% ${TMUX_PANE:+-t "$TMUX_PANE"} "$cmd"
	echo "show-format: opened $FILE in $viewer (pane to the right)"
else
	eval "exec $cmd"
fi
