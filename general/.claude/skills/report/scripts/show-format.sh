#!/usr/bin/env bash
# Open the closing-block example (references/format-example.md) for reading.
# Two rendered copies sit next to it and are rebuilt when it changes:
# format-example.rendered.md (for mdp) and format-example.pdf.
# mdp (default): the rendered markdown in mdp. pdf: the PDF only, no mdp.
# nvim/less: the raw example, in a pane to the right inside tmux.
# build: only the rebuild, no viewer (the format-pdf-refresh hook runs this).
# check: exit 1 when either copy is stale (inputs changed since the last build).
#
# Usage: show-format.sh [mdp|pdf|nvim|less|build|check]
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
FILE="$DIR/../references/format-example.md"
[ -f "$FILE" ] || {
	echo "show-format: missing $FILE" >&2
	exit 1
}

PDF="$DIR/../references/format-example.pdf"
RENDERED="$DIR/../references/format-example.rendered.md"
SHA="$PDF.sha"

# Hash of everything the PDF is built from; the PDF is current when it matches $SHA.
inputs_sha() {
	cat "$FILE" "$DIR/format-example.css" "$DIR/render-format-pdf.py" | sha256sum | cut -d' ' -f1
}

# Rebuild the PDF when its inputs changed: pandoc to HTML, then headless Chrome
# prints the HTML to PDF.
build_pdf() {
	local chrome
	[ -f "$PDF" ] && [ -f "$RENDERED" ] && [ "$(cat "$SHA" 2>/dev/null)" = "$(inputs_sha)" ] && return 0
	python3 "$DIR/render-format-pdf.py" --mdp "$FILE" "$RENDERED"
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
	inputs_sha >"$SHA"
	echo "show-format: rebuilt $PDF and $RENDERED"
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
[ -n "$viewer" ] || viewer=mdp
[ "$viewer" = mdp ] && ! command -v mdp >/dev/null && viewer=pdf
case "$viewer" in
mdp)
	build_pdf
	setsid -f mdp --no-edit "$RENDERED" >/dev/null 2>&1
	echo "show-format: opened $RENDERED in mdp"
	exit 0
	;;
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
check)
	[ -f "$PDF" ] && [ -f "$RENDERED" ] && [ "$(cat "$SHA" 2>/dev/null)" = "$(inputs_sha)" ] && exit 0
	echo "show-format: $PDF or $RENDERED is stale, run show-format.sh build" >&2
	exit 1
	;;
*)
	echo "usage: show-format.sh [mdp|pdf|nvim|less|build|check]" >&2
	exit 2
	;;
esac
if [ -n "${TMUX:-}" ]; then
	tmux split-window -h -l 50% ${TMUX_PANE:+-t "$TMUX_PANE"} "$cmd"
	echo "show-format: opened $FILE in $viewer (pane to the right)"
else
	eval "exec $cmd"
fi
