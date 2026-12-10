#!/usr/bin/env bash
# Synthetic tests for work-pre-push: each case prints PASS/FAIL against the expected decision.
set -u
here=$(cd "$(dirname "$0")" && pwd)
hook="$here/work-pre-push.sh"
mark="$here/work-hooks-mark.sh"
unset WORK_HOOKS_ROOTS
T=$(cd "$(mktemp -d)" && pwd -P)
export XDG_CACHE_HOME="$T/cache"
export XDG_CONFIG_HOME="$T/config"
H="$T/home"
export WORK="$H/work"
mkdir -p "$H/work" "$H/personal"
for r in "$H/work/repoA" "$H/personal/mine"; do
	git init -q "$r" && git -C "$r" commit -q --allow-empty -m one && git -C "$r" branch -q other && git -C "$r" commit -q --allow-empty -m two
done
fails=0
evidence="$here/evidence.py"
# $1=repo, $2=step: write the report the step would leave, so mark accepts it
give_evidence() {
	local dir
	dir=$(HOME="$H" python3 "$evidence" dir "$1")
	case "$2" in
	review) echo "review table" >"$dir/review.md" ;;
	validate) printf 'table\n\nVALIDATION: PASS\n' >"$dir/validation.md" ;;
	esac
}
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
run deny "$A" "$G push origin HEAD 2>&1 | tail -5"
run deny "$A" "$G push origin HEAD >/tmp/x 2>/dev/null"
run deny "$A" "$G push" WORK_HOOKS_CHILD=1
run deny "$P" "$G push" WORK_HOOKS_CHILD=1
echo "--- HEAD reviewed only"
HOME="$H" "$mark" review "$A" 2>&1 | grep -q "no review evidence" && echo "PASS mark refused review without evidence" || { echo "FAIL mark marked review without evidence"; fails=$((fails + 1)); }
give_evidence "$A" review
HOME="$H" "$mark" review "$A" >/dev/null
run deny "$A" "$G push"
echo "--- HEAD reviewed + validated"
ev_a=$(HOME="$H" python3 "$evidence" dir "$A")
printf 'VALIDATION: FAIL - x\n' >"$ev_a/validation.md"
HOME="$H" "$mark" validate "$A" 2>&1 | grep -q "no validate evidence" && echo "PASS mark refused a FAIL validation" || { echo "FAIL mark marked a FAIL validation"; fails=$((fails + 1)); }
give_evidence "$A" validate
HOME="$H" "$mark" validate "$A" >/dev/null
run allow "$A" "$G push"
run allow "$H" 'cd "$HOME/work/repoA" && '"$G"' push -u origin HEAD'
run allow "$A" "$G push origin HEAD 2>&1 | tail -5"
run allow "$A" "$G push origin HEAD > /tmp/x 2>/dev/null"
run allow "$A" "$G push origin HEAD &>/dev/null"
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
echo "--- change profile and reuse"
prof="$here/change-profile.py"
check() { # description, command...
	local what=$1; shift
	if "$@" >/dev/null 2>&1; then echo "PASS $what"; else echo "FAIL $what"; fails=$((fails + 1)); fi
}
O="$T/origin.git"; R="$H/work/repoR"
git init -q --bare "$O" && git init -q "$R" && git -C "$R" commit -q --allow-empty -m base
git -C "$R" remote add origin "$O" && git -C "$R" push -q origin HEAD:main && git -C "$R" fetch -q origin && git -C "$R" remote set-head origin main >/dev/null
git -C "$R" checkout -q -b f1 && printf 'x = 1\n' >"$R/a.py" && git -C "$R" add a.py && git -C "$R" commit -q -m "small change"
check "small change is light" bash -c "python3 '$prof' '$R' | grep -q '\"tier\": \"light\"'"
check "nothing to reuse before any pass" bash -c "! python3 '$prof' '$R' --can-reuse review"
give_evidence "$R" review
HOME="$H" "$mark" review "$R" --summary "small change" >/dev/null
git -C "$R" checkout -q -b f2 origin/main && git -C "$R" cherry-pick f1 >/dev/null
check "same patch on a new commit reuses review" python3 "$prof" "$R" --can-reuse review
check "validate never passed, no reuse" bash -c "! python3 '$prof' '$R' --can-reuse validate"
check "mark --reuse writes the review flag" env HOME="$H" "$mark" review "$R" --reuse
check "mark --reuse refuses validate" bash -c "! HOME='$H' '$mark' validate '$R' --reuse"
check "past summary shows up as similar" bash -c "python3 '$prof' '$R' | grep -q 'small change'"
printf 'requests==2\n' >"$R/requirements.txt" && git -C "$R" add requirements.txt && git -C "$R" commit -q -m deps
check "dependency file makes it full" bash -c "python3 '$prof' '$R' | grep -q '\"tier\": \"full\"'"
echo "--- kinds and playbooks"
check "python and deps files give code and deps kinds" bash -c "[[ \"\$(python3 '$prof' '$R' | python3 -c 'import json,sys; print(\" \".join(json.load(sys.stdin)[\"kinds\"]))')\" == 'code deps' ]]"
mkdir -p "$R/svc" && printf 'select 1;\n' >"$R/q.sql" && printf 'x\n' >"$R/svc/h.txt" && git -C "$R" add q.sql svc && git -C "$R" commit -q -m "sql and svc"
check "sql file gives sql kind" bash -c "python3 '$prof' '$R' | grep -q '\"sql\"'"
check "no api kind without a tree override" bash -c "! python3 '$prof' '$R' | grep -q '\"api\"'"
mkdir -p "$H/work/.claude/work-hooks/playbooks" "$H/work/.claude/skills/work-validate/references"
printf 'api repoR/svc/*\n' >"$H/work/.claude/work-hooks/kinds.txt"
check "kinds.txt adds api for the tree" bash -c "python3 '$prof' '$R' | grep -q '\"api\"'"
printf 'checklist\n' >"$H/work/.claude/skills/work-validate/references/validator-prompt.md"
printf 'TREE SQL PLAYBOOK\n' >"$H/work/.claude/work-hooks/playbooks/sql.md"
mkdir -p "$T/bin" && printf '#!/bin/sh\necho "{\\"type\\":\\"result\\",\\"result\\":\\"VALIDATION: FAIL - fake\\"}"\n' >"$T/bin/claude" && chmod +x "$T/bin/claude"
PATH="$T/bin:$PATH" HOME="$H" "$here/run-validator.sh" "$R" >/dev/null 2>&1
ev_r=$(HOME="$H" python3 "$evidence" dir "$R")
pf="$ev_r/prompt.md"
check "validator prompt uses the tree's sql playbook" grep -q 'TREE SQL PLAYBOOK' "$pf"
check "validator prompt falls back to the generic api playbook" grep -q '^# Playbook: API changes' "$pf"
check "fake FAIL verdict doesn't mark validate" bash -c "! ls '$XDG_CACHE_HOME'/work-hooks/*/$(git -C "$R" rev-parse HEAD).validate"
echo "--- evidence"
check "plain branch files evidence under the branch name" bash -c "[[ '$ev_r' == '$H/work/.evidence/repoR/f2/'* ]]"
check "FAIL run still leaves its validation.md" grep -q 'VALIDATION: FAIL - fake' "$ev_r/validation.md"
cat >"$T/bin/claude" <<'FAKE'
#!/bin/sh
printf '%s\n' '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"pytest -q"}}]}}'
printf '%s\n' '{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1","content":"3 passed"}]}}'
printf '%s\n' '{"type":"system","message":"plain string event"}' '"bare string line"'
printf '%s\n' '{"type":"result","result":"table\n\nVALIDATION: PASS"}'
FAKE
PATH="$T/bin:$PATH" HOME="$H" "$here/run-validator.sh" "$R" >/dev/null 2>&1
check "PASS run marks validate" ls "$XDG_CACHE_HOME"/work-hooks/*/"$(git -C "$R" rev-parse HEAD).validate"
check "commands.md has each command and its output" bash -c "grep -q 'pytest -q' '$ev_r/commands.md' && grep -q '3 passed' '$ev_r/commands.md'"
check "latest points at the newest sha" bash -c "[[ \$(readlink '$H/work/.evidence/repoR/f2/latest') == \$(basename '$ev_r') ]]"
check "INDEX.md lists the validate pass" grep -q "validate PASS .*$ev_r" "$H/work/.evidence/INDEX.md"
git -C "$R" checkout -q -b feature/abc-12-thing
check "ticket in the branch names the folder" bash -c "HOME='$H' python3 '$evidence' dir '$R' | grep -q '/.evidence/repoR/ABC-12/'"
printf '~/ev/{branch}/{sha}\n' >"$H/work/.claude/work-hooks/evidence-layout"
check "tree layout file moves evidence anywhere" bash -c "HOME='$H' python3 '$evidence' dir '$R' | grep -q '^$H/ev/feature-abc-12-thing/'"
rm -rf "$T"
echo "failures: $fails"
