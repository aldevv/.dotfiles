#!/usr/bin/env bash
# Record that a step passed for a repo's current HEAD, so work-pre-push.sh lets the push through,
# and log the pass so later pushes of the same commits can reuse it. The step's evidence must already be in
# the change's evidence folder (evidence.py): review.md for review, validation.md ending in PASS for validate.
# Usage: work-hooks-mark.sh <review|validate> [repo path] [--reuse] [--summary "one line: what kind of change"]
#   --reuse  mark only if every commit in the change already passed this step before (checked by change-profile.py)
set -euo pipefail

step=${1:?usage: work-hooks-mark.sh <review|validate> [repo path] [--reuse] [--summary text]}
shift
repo_path=$PWD
reuse=0
summary=""
while [[ $# -gt 0 ]]; do
	case "$1" in
	--reuse) reuse=1 ;;
	--summary) summary=${2:-}; shift ;;
	*) repo_path=$1 ;;
	esac
	shift
done
case "$step" in review | validate) ;; *) echo "unknown step: $step" >&2; exit 2 ;; esac

here=$(cd "$(dirname "$0")" && pwd)
root=$(git -C "$repo_path" rev-parse --show-toplevel)
sha=$(git -C "$root" rev-parse HEAD)

# Refuse to mark a dirty tree: the flag must describe exactly what gets pushed.
if [[ -n "$(git -C "$root" status --porcelain --untracked-files=no)" ]]; then
	echo "refusing: $root has uncommitted changes, commit first so the flag matches HEAD" >&2
	exit 1
fi

if [[ "$reuse" == 1 ]] && ! python3 "$here/change-profile.py" "$root" --can-reuse "$step"; then
	echo "refusing: not every commit in $root has passed $step before, run the step" >&2
	exit 1
fi

# A reused pass has no new report of its own, so its evidence is a note pointing at the earlier pass.
evidence_dir=$(python3 "$here/evidence.py" dir "$root")
if [[ "$reuse" == 1 ]]; then
	note="Reused earlier $step pass: every commit's patch already passed $step (see the history and INDEX.md)."
	case "$step" in
	review) printf '%s\n' "$note" >"$evidence_dir/review.md" ;;
	validate) printf '%s\n\nVALIDATION: PASS\n' "$note" >"$evidence_dir/validation.md" ;;
	esac
fi
if ! python3 "$here/evidence.py" check "$root" "$step"; then
	echo "refusing: no $step evidence in $evidence_dir, run the step so it writes its report there" >&2
	exit 1
fi

flag_dir="${XDG_CACHE_HOME:-$HOME/.cache}/work-hooks/$(printf '%s' "$root" | shasum | cut -c1-16)"
mkdir -p "$flag_dir"
printf '%s %s %s\n' "$(date -u +%FT%TZ)" "$root" "$sha" >"$flag_dir/$sha.$step"
record=(python3 "$here/change-profile.py" "$root" --record "$step" --summary "$summary")
[[ "$reuse" == 1 ]] && record+=(--reused)
"${record[@]}"
evidence_args=("$root" "$step")
[[ "$reuse" == 1 ]] && evidence_args+=(--reused)
python3 "$here/evidence.py" record "${evidence_args[@]}" >/dev/null
echo "marked $step for $root at ${sha:0:10}$([[ "$reuse" == 1 ]] && echo ' (reused earlier pass)'), evidence in $evidence_dir"
