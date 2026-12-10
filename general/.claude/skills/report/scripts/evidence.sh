#!/usr/bin/env bash
# Save one piece of evidence into the item's report folder, numbered in the order taken:
#   ~/reports/<date>/[<status>/]<slug>/evidence/<NN>-<name>.<ext>
#
# Usage:
#   evidence.sh <ticket-slug> <name> -- <command...>   run it, keep the command, output and exit code (.log)
#   evidence.sh <ticket-slug> <name> --file <path>     copy an existing file in (screenshot, JSON, ...)
# Prints the saved path on stderr as `evidence: <path>`; with a command, exits with its exit code.
set -uo pipefail

slug=${1:?usage: evidence.sh <ticket-slug> <name> (-- <command...> | --file <path>)}
name=${2:?name missing}
mode=${3:-}
shift 3 2>/dev/null || true

dir="$("$(dirname "$0")/report-path.sh" --dir "$slug")/evidence"
n=$(printf '%02d' $(($(find "$dir" -maxdepth 1 -type f | wc -l) + 1)))

case $mode in
--file)
	src=${1:?--file needs a path}
	base=$(basename "$src")
	ext=""
	[[ $base == *.* ]] && ext=".${base##*.}"
	out="$dir/$n-$name$ext"
	cp "$src" "$out" || exit 1
	rc=0
	;;
--)
	[ $# -gt 0 ] || {
		echo "evidence.sh: no command after --" >&2
		exit 2
	}
	out="$dir/$n-$name.log"
	{
		printf '$ %s\n# %s in %s\n\n' "$*" "$(date -Is)" "$PWD"
	} >"$out"
	"$@" 2>&1 | tee -a "$out"
	rc=${PIPESTATUS[0]}
	printf '\n# exit %s\n' "$rc" >>"$out"
	;;
*)
	echo "usage: evidence.sh <ticket-slug> <name> (-- <command...> | --file <path>)" >&2
	exit 2
	;;
esac
echo "evidence: $out" >&2
exit "$rc"
