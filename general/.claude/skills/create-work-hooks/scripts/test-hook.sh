#!/usr/bin/env bash
# Synthetic tests for work-pre-push: each case prints PASS/FAIL against the expected decision.
set -u
here=$(cd "$(dirname "$0")" && pwd)
hook="$here/work-pre-push.sh"
mark="$here/work-hooks-mark.sh"
unset WORK_HOOKS_ROOTS
T=$(mktemp -d)
export XDG_CACHE_HOME="$T/cache"
export XDG_CONFIG_HOME="$T/config"
H="$T/home"
export WORK="$H/work"
mkdir -p "$H/work" "$H/personal"
for r in "$H/work/repoA" "$H/personal/mine"; do
	git init -q "$r" && git -C "$r" commit -q --allow-empty -m one && git -C "$r" branch -q other && git -C "$r" commit -q --allow-empty -m two
done
fails=0
run() { # expected(deny|allow) cwd command [env...]
	local want=$1 cwd=$2 cmd=$3
	shift 3
	local out
	out=$(jq -nc --arg c "$cmd" --arg d "$cwd" '{tool_name:"Bash",tool_input:{command:$c},cwd:$d}' | env HOME="$H" "$@" bash "$hook")
	local got=allow
	grep -q '"deny"' <<<"$out" && got=deny
	if [[ "$got" == "$want" ]]; then echo "PASS $want: $cmd"; else echo "FAIL want $want got $got: $cmd  ($out)"; fails=$((fails + 1)); fi
}
A="$H/work/repoA"
P="$H/personal/mine"
G=git
echo "--- no flags"
run deny "$A" "$G push"
run deny "$H" "cd $A && $G push origin HEAD"
run deny "$H" "cd \"$A\" && $G push"
run deny "$H" 'cd "$HOME/work/repoA" && '"$G"' push'
run deny "$H" 'cd $WORK/repoA && '"$G"' push'
run deny "$H" 'cd ~/work/repoA; '"$G"' push'
run deny "$H" "$G -C \"$A\" push"
run deny "$P" "$G -C $P status && cd $A && $G push"
run deny "$A" "bash -c '$G push'"
run deny "$A" "bash -lc \"$G push origin x\""
run deny "$A" "echo \`$G push\`"
run deny "$A" "/usr/bin/$G push"
run deny "$A" "$G -c core.x=y push"
run deny "$A" "eval \"$G push\""
run deny "$A" "FOO=1 $G push"
run deny "$A" "glab mr create --fill"
run allow "$A" "$G commit -m \"explain why $G push is gated\""
run allow "$A" "$G status"
run allow "$A" "$G stash push -m x"
run allow "$P" "$G push"
run allow "$A" "$G push origin --delete old"
run allow "$H" "cd $P && $G commit -q --allow-empty -m x && $G pull && $G push"
run deny "$A" "$G push --all"
run deny "$A" "$G push" WORK_HOOKS_CHILD=1
run deny "$P" "$G push" WORK_HOOKS_CHILD=1
echo "--- HEAD reviewed only"
HOME="$H" "$mark" review "$A" >/dev/null
run deny "$A" "$G push"
echo "--- HEAD reviewed + validated"
HOME="$H" "$mark" validate "$A" >/dev/null
run allow "$A" "$G push"
run allow "$H" 'cd "$HOME/work/repoA" && '"$G"' push -u origin HEAD'
run deny "$A" "$G push origin other"
run deny "$A" "$G push origin other:main"
run allow "$A" "$G push origin HEAD:refs/heads/x"
run allow "$A" "gh pr create --fill"
echo "--- reviewed HEAD, history changes or hidden pushes in the same command"
run deny "$A" "$G commit -q --allow-empty -m x && $G push"
run deny "$A" "$G checkout other && $G push"
run deny "$A" "$G pull --rebase && $G push"
run deny "$A" "$G push --tags"
run deny "$A" "$G push --follow-tags"
run allow "$A" "$G push -u origin HEAD"
git -C "$A" branch -q x2
run allow "$H" "pushd $A && $G push"
echo "--- shell keywords and wrappers (no flags on branch other)"
run deny "$A" "for r in a; do $G push origin other; done"
run deny "$A" "if true; then $G push origin other; fi"
run deny "$A" "timeout 60 $G push origin other"
run deny "$A" "echo other | xargs $G push origin"
run deny "$H" "x=$A; cd \$x && $G push"
run deny "$H" "$G --git-dir=$A/.git --work-tree=$A push origin other"
run deny "$H" "GIT_DIR=$A/.git $G push origin other"
run deny "$A" "$G -c alias.p=push p origin other"
echo "--- heredocs"
run allow "$A" "cat > /tmp/notes <<'EOF'
don't forget: $G push later
EOF"
run deny "$A" "$G push origin other <<'EOF'
it's fine
EOF"
echo "--- validator child"
run deny "$P" "python3 -c 'import os; os.system(\"$G push\")'" WORK_HOOKS_CHILD=1
run deny "$P" "glab api -X POST projects/1/merge_requests" WORK_HOOKS_CHILD=1
run allow "$P" "glab api projects/1/pipelines" WORK_HOOKS_CHILD=1
run allow "$P" "ls" WORK_HOOKS_CHILD=1
run deny "$P" "glab api projects/1/merge_requests --method=POST" WORK_HOOKS_CHILD=1
run deny "$P" "glab api projects/1/merge_requests/2/notes -f body=x" WORK_HOOKS_CHILD=1
run deny "$P" "gh api repos/o/r/pulls -f title=x" WORK_HOOKS_CHILD=1
echo "--- gated root follows WORK"
mkdir -p "$T/elsewhere" && git init -q "$T/elsewhere/r" && git -C "$T/elsewhere/r" commit -q --allow-empty -m one
run deny "$T/elsewhere/r" "glab mr create --fill" WORK="$T/elsewhere"
run allow "$T/elsewhere/r" "glab mr create --fill"
echo "--- gated roots from the roots file"
mkdir -p "$T/config/work-hooks" && printf '%s\n' "$H/work" "$T/elsewhere" >"$T/config/work-hooks/roots"
run deny "$T/elsewhere/r" "glab mr create --fill"
run deny "$A" "$G push origin other"
run allow "$P" "$G push"
rm "$T/config/work-hooks/roots"
echo "--- new commit"
git -C "$A" commit -q --allow-empty -m three
run deny "$A" "$G push"
echo "--- mark refuses dirty tree"
echo x >"$A/f" && git -C "$A" add f
HOME="$H" "$mark" review "$A" 2>&1 | grep -q refusing && echo "PASS mark refused dirty tree" || { echo "FAIL mark did not refuse"; fails=$((fails + 1)); }
rm -rf "$T"
echo "failures: $fails"
