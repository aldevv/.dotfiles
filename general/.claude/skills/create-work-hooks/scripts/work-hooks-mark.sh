#!/usr/bin/env bash
# Record that a step passed for a repo's current HEAD, so work-pre-push.sh lets the push through.
# $1 = step (review | validate), $2 = any path inside the repo (default: current directory)
set -euo pipefail

step=${1:?usage: work-hooks-mark.sh <review|validate> [repo path]}
repo_path=${2:-$PWD}
case "$step" in review | validate) ;; *) echo "unknown step: $step" >&2; exit 2 ;; esac

root=$(git -C "$repo_path" rev-parse --show-toplevel)
sha=$(git -C "$root" rev-parse HEAD)

# Refuse to mark a dirty tree: the flag must describe exactly what gets pushed.
if [[ -n "$(git -C "$root" status --porcelain --untracked-files=no)" ]]; then
	echo "refusing: $root has uncommitted changes, commit first so the flag matches HEAD" >&2
	exit 1
fi

flag_dir="${XDG_CACHE_HOME:-$HOME/.cache}/work-hooks/$(printf '%s' "$root" | shasum | cut -c1-16)"
mkdir -p "$flag_dir"
printf '%s %s %s\n' "$(date -u +%FT%TZ)" "$root" "$sha" >"$flag_dir/$sha.$step"
echo "marked $step for $root at ${sha:0:10}"
