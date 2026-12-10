#!/usr/bin/env bash
# List every Claude-related file under a folder, with its kind and size, so an audit
# starts from a real file list. Read-only.
#
# Usage: inventory.sh <folder> [--mine | --summary]
#   default: TSV rows `kind<TAB>lines<TAB>hash<TAB>owner<TAB>path` (path relative to <folder>;
#   the 8-char content hash groups identical copies of a file across repos)
#   --mine: only rows whose owner is `mine`
#   --summary: per-kind file and line totals, plus the always-loaded memory size
#
# Owner: `mine` when the operator can edit it freely: untracked or gitignored files, files
# outside any git repo, and tracked files whose every commit is by the operator. `managed`
# when the file carries a "managed by ... DO NOT EDIT" header. `others` for any other tracked
# file (another author in its history). Operator emails: the global and repo-local
# user.email, plus any in $CBP_OWNER_EMAILS (space-separated). Authors come from one
# `git log` per repo, not one per file.
#
# Kinds: memory (CLAUDE.md, CLAUDE.local.md, AGENTS.md), rule (.claude/rules), lazy
# (.claude/lazy*), skill (SKILL.md), skill-file (anything else in a skill dir), agent,
# command, hook (hook scripts and hooks.json), settings (.claude/settings*.json,
# my-settings.json), mcp (.mcp.json), plugin (plugin.json, marketplace.json), other
# (anything else under .claude/).
set -euo pipefail
root=${1:?usage: inventory.sh <folder> [--mine | --summary]}
root=$(cd "$root" && pwd)
mode=${2:-}

kind_of() {
	case $1 in
	*/CLAUDE.md | */CLAUDE.local.md | */AGENTS.md | CLAUDE.md | CLAUDE.local.md | AGENTS.md) echo memory ;;
	*/.claude/rules/*) echo rule ;;
	*/.claude/lazy*/*) echo lazy ;;
	*/SKILL.md) echo skill ;;
	*/skills/*) echo skill-file ;;
	*/agents/*.md) echo agent ;;
	*/commands/*) echo command ;;
	*/.claude/hooks/* | .claude/hooks/* | */hooks/hooks.json) echo hook ;;
	*/settings*.json | */my-settings.json) echo settings ;;
	*/.mcp.json | .mcp.json) echo mcp ;;
	*/plugin.json | */marketplace.json) echo plugin ;;
	*) echo other ;;
	esac
}

prune='-name .git -o -name node_modules -o -name vendor -o -name dist -o -name build'

list_files() {
	# shellcheck disable=SC2086
	find "$root" \( $prune \) -prune -o \
		-type f \( -name CLAUDE.md -o -name CLAUDE.local.md -o -name AGENTS.md -o -name .mcp.json \
		-o -name plugin.json -o -name marketplace.json -o -path '*/.claude/*' -o -path '*/.claude-plugin/*' \
		-o -path '*/plugins/*/skills/*' -o -path '*/plugins/*/agents/*.md' -o -path '*/plugins/*/commands/*' \
		-o -path '*/hooks/hooks.json' \) -print 2>/dev/null |
		grep -vE '/\.claude/(projects|todos|shell-snapshots|statsig|plugins/cache|cache|ide|logs|debug|file-history|worktrees)/' |
		sort
}

# Repo roots: the one holding <folder>, plus every nested checkout (.git dir or file).
list_repos() {
	git -C "$root" rev-parse --show-toplevel 2>/dev/null || true
	# shellcheck disable=SC2086
	find "$root" \( -name node_modules -o -name vendor -o -name dist -o -name build \) -prune -o \
		-name .git -printf '%h\n' -prune 2>/dev/null
}

# Prints `<abs path>\t<owner>` for every tracked file in <repo> that is in the files list.
repo_owners() {
	local repo=$1 rel_list=$2 mine
	mine="$global_emails $(git -C "$repo" config user.email 2>/dev/null || true)"
	{
		git -C "$repo" -c core.quotePath=false ls-files -z --full-name -- "${@:3}" 2>/dev/null |
			tr '\0' '\n' | sed 's/^/T\t/'
		git -C "$repo" -c core.quotePath=false log --cc --format='A%x09%ae' --name-only -- "${@:3}" 2>/dev/null
	} | awk -F'\t' -v repo="$repo" -v mine=" $mine " -v rel_list="$rel_list" '
		BEGIN { while ((getline l < rel_list) > 0) want[l] = 1 }
		$1 == "T" && NF == 2 { tracked[$2] = 1; next }
		$1 == "A" && NF == 2 { email = $2; next }
		$0 == "" { next }
		{ seen[$0] = 1; if (index(mine, " " email " ") == 0) foreign[$0] = 1 }
		END {
			for (p in tracked) if (p in want)
				print repo "/" p "\t" ((p in foreign) ? "others" : "mine")
		}'
}

global_emails="$(git config --global user.email 2>/dev/null || true) ${CBP_OWNER_EMAILS:-}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

list_files >"$tmp/files"
list_repos | sort -u | awk '{ print length($0) "\t" $0 }' | sort -rn | cut -f2- >"$tmp/repos"

# Longest repo root that contains each file; files in no repo get none.
awk -v repos="$tmp/repos" '
	BEGIN { while ((getline r < repos) > 0) R[++n] = r }
	{ for (i = 1; i <= n; i++) if (index($0, R[i] "/") == 1) { print R[i] "\t" substr($0, length(R[i]) + 2); next } }
' "$tmp/files" >"$tmp/by-repo"

: >"$tmp/owners"
while IFS= read -r repo; do
	awk -F'\t' -v r="$repo" '$1 == r { print $2 }' "$tmp/by-repo" >"$tmp/rel"
	[[ -s $tmp/rel ]] || continue
	mapfile -t rels <"$tmp/rel"
	repo_owners "$repo" "$tmp/rel" "${rels[@]}" >>"$tmp/owners"
done <"$tmp/repos"

tr '\n' '\0' <"$tmp/files" | xargs -0 -r md5sum | awk '{ print substr($1, 1, 8) "\t" substr($0, 35) }' >"$tmp/hashes"
tr '\n' '\0' <"$tmp/files" | xargs -0 -r env LC_ALL=C awk '
	FNR <= 3 && tolower($0) ~ /do not edit/ { print FILENAME; nextfile }' >"$tmp/managed"
tr '\n' '\0' <"$tmp/files" | xargs -0 -r wc -l | awk '$2 != "total" { n = $1; sub(/^ *[0-9]+ /, ""); print n "\t" $0 }' >"$tmp/lines"

rows() {
	awk -F'\t' -v root="$root" -v dir="$tmp" '
		BEGIN {
			while ((getline l < (dir "/hashes")) > 0) { split(l, a, "\t"); hash[a[2]] = a[1] }
			while ((getline l < (dir "/lines")) > 0) { split(l, a, "\t"); lines[a[2]] = a[1] }
			while ((getline l < (dir "/managed")) > 0) managed[l] = 1
			while ((getline l < (dir "/owners")) > 0) { split(l, a, "\t"); owner[a[1]] = a[2] }
		}
		{
			f = $0
			o = (f in managed) ? "managed" : ((f in owner) ? owner[f] : "mine")
			print substr(f, length(root) + 2) "\t" (f in lines ? lines[f] : 0) "\t" hash[f] "\t" o
		}' "$tmp/files" |
		while IFS=$'\t' read -r rel n h o; do
			printf '%s\t%s\t%s\t%s\t%s\n' "$(kind_of "/$rel")" "$n" "$h" "$o" "$rel"
		done | sort
}

if [[ $mode == --mine ]]; then
	rows | awk -F'\t' '$4 == "mine"'
elif [[ $mode == --summary ]]; then
	rows | awk -F'\t' '
		{ files[$1]++; lines[$1] += $2; total += $2; n++; own[$4]++ }
		$1 == "memory" { mem += $2 }
		END {
			for (k in files) printf "%-11s %5d files %7d lines\n", k, files[k], lines[k]
			printf "total       %5d files %7d lines\n", n, total
			printf "memory files (loaded when Claude starts in or below their folder): %d lines\n", mem
			printf "owner: mine %d, others %d, managed %d\n", own["mine"], own["others"], own["managed"]
		}' | sort
else
	rows
fi
