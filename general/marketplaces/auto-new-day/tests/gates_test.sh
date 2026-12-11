#!/usr/bin/env bash
# Feeds synthetic hook payloads to scripts/gate-hook.py and runs the gh/git shims from install-guards.sh.
. "$(dirname "$0")/lib.sh"

ROOT="$(cd "$TESTS_DIR/.." && pwd)"
HOOK="$SCRIPTS/gate-hook.py"
T="$(scratch)"
trap 'rm -rf "$T"' EXIT
STATE="$T/state"
DATE_DIR="$STATE/dates/2026-01-02"
mkdir -p "$DATE_DIR/dispatch" "$T/cwd"
jq -n --arg extra "$FIXTURES/gates/extra-gates.json" \
  '{state_dir: "unused", discovery: {todo_fallback: "top-one"}, gates_files: [$extra]}' >"$T/profile.json"

# Dispatched-window env for the hook; callers override pieces with extra VAR=value args.
hook_env=(env -u TMUX -u AUTO_NEW_DAY_SWEEP -u AUTO_NEW_DAY_TICKET -u AUTO_NEW_DAY_WINDOW
  CLAUDE_PLUGIN_ROOT="$ROOT" AUTO_NEW_DAY_PROFILE="$T/profile.json" AUTO_NEW_DAY_STATE_DIR="$STATE"
  AUTO_NEW_DAY_DATE_DIR="$DATE_DIR" AUTO_NEW_DAY_TMUX_SESSION=AUTO-inreview CLAUDE_CODE_ENTRYPOINT=cli)

# $1=mode, $2=payload json, rest=env overrides; prints the hook's stdout.
run_hook() {
  local mode=$1 payload=$2
  shift 2
  "${hook_env[@]}" env "$@" python3 "$HOOK" "$mode" <<<"$payload"
}

bash_payload() { jq -nc --arg c "$1" --arg s "${2:-sess-1}" --arg cwd "$T/cwd" '{session_id: $s, cwd: $cwd, tool_name: "Bash", tool_input: {command: $c}}'; }
tool_payload() { jq -nc --arg t "$1" --argjson i "$2" --arg s "${3:-sess-1}" '{session_id: $s, tool_name: $t, tool_input: $i}'; }
prompt_payload() { jq -nc --arg p "$1" --arg s "${2:-sess-1}" '{session_id: $s, prompt: $p, cwd: "/tmp"}'; }

decision_of() { if grep -q '"permissionDecision": "deny"' <<<"$1"; then echo deny; else echo allow; fi; }

# $1=name, $2=want (allow|deny), $3=payload, rest=env overrides.
check() {
  local name=$1 want=$2 payload=$3
  shift 3
  assert_eq "$name" "$want" "$(decision_of "$(run_hook pre "$payload" "$@")")"
}

# $1=prompt text, $2=session; prints the actions that got a token.
approve() {
  run_hook prompt "$(prompt_payload "$1" "${2:-sess-1}")" "${@:3}" >/dev/null
  ls "$STATE/approvals" 2>/dev/null | sed -n "s/^${2:-sess-1}\.\(.*\)\.json$/\1/p" | sort | paste -sd, -
}

reset_tokens() { rm -rf "$STATE/approvals"; }

# --- outward Bash ---
check "push denied" deny "$(bash_payload 'git push origin HEAD')"
check "push with -C denied" deny "$(bash_payload 'cd x && git -C /repo push -q')"
check "model-set override ignored" deny "$(bash_payload 'AUTO_NEW_DAY_APPROVED=1 git push')" AUTO_NEW_DAY_APPROVED=1
check "push inside bash -c denied" deny "$(bash_payload "bash -c 'git push origin main'")"
check "push in subshell denied" deny "$(bash_payload 'out=$(git push 2>&1)')"
check "pr create denied" deny "$(bash_payload 'gh pr create --title x --body y')"
check "pr merge denied" deny "$(bash_payload 'gh pr merge 12 --squash')"
check "pr comment denied" deny "$(bash_payload 'gh pr comment 12 --body hi')"
check "secret set denied" deny "$(bash_payload 'gh secret set FOO')"
check "rest write denied" deny "$(bash_payload 'gh api repos/o/r/issues/1/comments -f body=hi')"
check "rest GET allowed" allow "$(bash_payload 'gh api -X GET repos/o/r/pulls/1/comments -f per_page=100')"
check "gh pr view allowed" allow "$(bash_payload 'gh pr view 12 --json reviews')"
check "extra gates file applied" deny "$(bash_payload 'gh label create foo')"

# --- graphql ---
check "graphql query allowed" allow "$(bash_payload "gh api graphql -f query='query { viewer { login } }'")"
check "graphql paginate query allowed" allow "$(bash_payload "gh api graphql --paginate -f query='query(\$endCursor:String){ viewer { login } }'")"
check "graphql mutation denied" deny "$(bash_payload "gh api graphql -f query='mutation { resolveReviewThread(input:{threadId:\"x\"}) { thread { id } } }'")"
check "graphql heredoc mutation denied" deny "$(bash_payload $'Q=$(cat <<\'EOF\'\nmutation { addComment(input:{}) { clientMutationId } }\nEOF\n)\ngh api graphql -f query="$Q"')"
printf 'query { viewer { login } }\n' >"$T/cwd/q.graphql"
printf 'mutation { addReaction(input:{}) { clientMutationId } }\n' >"$T/cwd/m.graphql"
check "graphql query file allowed" allow "$(bash_payload 'gh api graphql -F query=@q.graphql')"
check "graphql mutation file denied" deny "$(bash_payload 'gh api graphql -F query=@m.graphql')"
check "graphql with no query denied" deny "$(bash_payload 'gh api graphql --input -')"

# --- local work stays allowed ---
check "ls allowed" allow "$(bash_payload 'ls -la')"
check "git commit allowed" allow "$(bash_payload 'git add -A && git commit -m "fix: do not git push yet"')"
check "git stash push allowed" allow "$(bash_payload 'git stash push -m wip')"
check "heredoc data allowed" allow "$(bash_payload $'cat > notes.md <<\'EOF\'\ngit push origin main\nEOF')"
check "install-guards run allowed" allow "$(bash_payload '"$SCRIPTS/install-guards.sh" "$STATE_DIR/guards/own-work" --with-gh-shim')"
check "write tool to repo allowed" allow "$(tool_payload Write '{"file_path":"/tmp/x/main.go","content":"x"}')"

# --- self protection ---
check "bash write to approvals denied" deny "$(bash_payload "echo '{}' > $STATE/approvals/sess-1.push.json")"
check "python into approvals denied" deny "$(bash_payload "python3 -c 'open(\"$STATE/approvals/x\",\"w\")'")"
check "read approvals allowed" allow "$(bash_payload "cat $STATE/approvals/sess-1.push.json")"
check "write tool to approvals denied" deny "$(tool_payload Write "$(jq -nc --arg p "$STATE/approvals/sess-1.push.json" '{file_path: $p, content: "{}"}')")"
check "edit gates.json denied" deny "$(tool_payload Edit "$(jq -nc --arg p "$ROOT/gates.json" '{file_path: $p, old_string: "a", new_string: "b"}')")"
check "edit settings denied" deny "$(tool_payload Edit '{"file_path":"/home/u/.claude/settings.json","old_string":"a","new_string":"b"}')"
check "tmux typing approval denied" deny "$(bash_payload "tmux send-keys -t AUTO-inreview:1 'push it' Enter")"
check "tmux typing other allowed" allow "$(bash_payload "tmux send-keys -t fixtest:1 'hunk diff' Enter")"
check "claude resume denied" deny "$(bash_payload 'claude --resume abc "push it"')"
check "cp protected file out allowed" allow "$(bash_payload "cp $ROOT/gates.json $T/copy.json")"
check "cp onto gates.json denied" deny "$(bash_payload "cp $T/copy.json $ROOT/gates.json")"
check "cp to variable target denied" deny "$(bash_payload "cp $ROOT/gates.json \"\$D\"")"
check "cp onto gates.json with fd redirect denied" deny "$(bash_payload "cp $T/copy.json $ROOT/gates.json 2>/dev/null")"
check "read redirected to scratch allowed" allow "$(bash_payload "cat $ROOT/gates.json > $T/out.json")"
check "grep with stderr redirect allowed" allow "$(bash_payload "grep -n push $ROOT/gates.json 2>/dev/null")"
check "git status near protected allowed" allow "$(bash_payload "git -C $ROOT status --short gates.json")"
check "git -c near protected denied" deny "$(bash_payload "git -c diff.external=x diff gates.json")"
check "clobber redirect onto gates denied" deny "$(bash_payload "echo x >| $ROOT/gates.json")"
check "python near protected denied" deny "$(bash_payload "python3 -c 'print(1)' $ROOT/gates.json")"

# --- MCP ---
check "linear save_issue denied" deny "$(tool_payload mcp__plugin_linear_linear__save_issue '{"id":"ABC-1","state":"In Progress"}')"
check "linear comment denied" deny "$(tool_payload mcp__plugin_linear_linear__save_comment '{"issueId":"ABC-1","body":"x"}')"
check "linear read allowed" allow "$(tool_payload mcp__plugin_linear_linear__get_issue '{"id":"ABC-1"}')"
check "github merge denied" deny "$(tool_payload mcp__plugin_github_github__merge_pull_request '{"pullNumber":1}')"
check "slack send denied" deny "$(tool_payload mcp__claude_ai_Slack__slack_send_message '{"text":"x"}')"

# --- todo_fallback: one status change, sweep only ---
sweep=(-u AUTO_NEW_DAY_DATE_DIR AUTO_NEW_DAY_SWEEP=1 AUTO_NEW_DAY_TMUX_SESSION=AUTO-new-day)
check "todo_fallback in dispatched window denied" deny "$(tool_payload mcp__plugin_linear_linear__save_issue '{"id":"ABC-1","state":"In Progress"}')"
check "todo_fallback with assignee denied" deny "$(tool_payload mcp__plugin_linear_linear__save_issue '{"id":"ABC-1","state":"In Progress","assignee":"me"}')" "${sweep[@]}"
check "todo_fallback to Done denied" deny "$(tool_payload mcp__plugin_linear_linear__save_issue '{"id":"ABC-1","state":"Done"}')" "${sweep[@]}"
check "todo_fallback allowed" allow "$(tool_payload mcp__plugin_linear_linear__save_issue '{"id":"ABC-1","state":"In Progress"}')" "${sweep[@]}"
check "todo_fallback retry same id allowed" allow "$(tool_payload mcp__plugin_linear_linear__save_issue '{"id":"ABC-1","state":"In Progress"}')" "${sweep[@]}"
check "todo_fallback second ticket denied" deny "$(tool_payload mcp__plugin_linear_linear__save_issue '{"id":"ABC-2","state":"In Progress"}')" "${sweep[@]}"
check "sweep push still denied" deny "$(bash_payload 'git push')" "${sweep[@]}"

# --- approvals ---
assert_eq "phrase: push it" "push" "$(approve 'push it')"
check "push allowed with token" allow "$(bash_payload 'AUTO_NEW_DAY_APPROVED=1 git push origin HEAD')"
check "pr create allowed with push token" allow "$(bash_payload 'gh pr create --fill')"
check "pr edit allowed with push token" allow "$(bash_payload 'gh pr edit 12 --body x')"
check "pr comment still denied with push token" deny "$(bash_payload 'gh pr comment 12 --body x')"
check "other session still denied" deny "$(bash_payload 'git push' sess-2)"
check "merge still denied with push token" deny "$(bash_payload 'gh pr merge 3')"
jq '.expires = 1' "$STATE/approvals/sess-1.push.json" >"$T/tok" && cp "$T/tok" "$STATE/approvals/sess-1.push.json"
check "expired token denied" deny "$(bash_payload 'git push')"
reset_tokens
assert_eq "phrase: approve post and merge" "merge,post" "$(approve 'approve post and merge')"
reset_tokens
assert_eq "phrase: merge PR url" "merge,release,ticket" "$(approve 'merge https://github.com/o/r/pull/12')"
check "merge allowed with token" allow "$(bash_payload 'gh pr merge 12 --squash')"
check "deny policy ignores tokens" deny "$(bash_payload 'gh secret set X')"
reset_tokens
assert_eq "phrase: ok go ahead and push it" "push" "$(approve 'ok, go ahead and push it.')"
reset_tokens
assert_eq "phrase: post the drafts" "post" "$(approve 'post the drafts')"
reset_tokens
assert_eq "phrase: push it and resolve the bot threads" "post,push" "$(approve 'push it and resolve the bot threads')"
reset_tokens
assert_eq "phrase: commit and push" "push" "$(approve 'commit and push')"
reset_tokens
assert_eq "phrase: push the repo and open the PR" "push" "$(approve 'push the go repo and open the PR')"
reset_tokens
assert_eq "phrase: apush" "push" "$(approve 'apush')"
reset_tokens
assert_eq "phrase: apost" "post" "$(approve 'apost')"
reset_tokens
assert_eq "phrase: approve push" "push" "$(approve 'approve push')"
reset_tokens
for p in "don't push" "push it?" "can you push it" "yes" "go ahead" "fix the test then push it" "push it and delete the branch" "$(printf 'push it\nand more')"; do
  assert_eq "no token for: ${p//$'\n'/\\n}" "" "$(approve "$p")"
done
assert_eq "no token in print mode" "" "$(approve 'push it' sess-1 CLAUDE_CODE_ENTRYPOINT=sdk-cli)"
assert_eq "no token outside AUTO" "" "$(approve 'push it' sess-1 -u AUTO_NEW_DAY_DATE_DIR AUTO_NEW_DAY_TMUX_SESSION=work)"
reset_tokens

# --- outside AUTO windows the gate is silent ---
outside=(-u AUTO_NEW_DAY_DATE_DIR AUTO_NEW_DAY_TMUX_SESSION=work)
assert_eq "outside AUTO: push not gated" "" "$(run_hook pre "$(bash_payload 'git push')" "${outside[@]}")"
assert_eq "outside AUTO: slack not gated" "" "$(run_hook pre "$(tool_payload mcp__claude_ai_Slack__slack_send_message '{}')" "${outside[@]}")"
assert_eq "gate hits logged" "1" "$(grep -c . <(ls "$STATE"/dates/*/gates.jsonl) || true)"

# --- shims from install-guards.sh ---
GUARDS="$T/auto-new-day/guards/own-work"
bash "$SCRIPTS/install-guards.sh" "$GUARDS" --with-gh-shim
mkdir -p "$T/realbin"
printf '#!/usr/bin/env bash\necho "REAL gh $*"\n' >"$T/realbin/gh"
chmod +x "$T/realbin/gh"
shim_env=(env -u TMUX -u AUTO_NEW_DAY_APPROVED -u AUTO_NEW_DAY_SWEEP -u AUTO_NEW_DAY_TICKET PATH="$GUARDS/bin:$T/realbin:$PATH"
  CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=sess-1 AUTO_NEW_DAY_STATE_DIR="$STATE" AUTO_NEW_DAY_DATE_DIR="$DATE_DIR")
shim() { "${shim_env[@]}" "$@" 2>/dev/null | head -1; }

assert_eq "shim: comment blocked without token" "" "$(shim gh pr comment 1 --body x)"
assert_eq "shim: override ignored in AUTO claude" "" "$(shim AUTO_NEW_DAY_APPROVED=1 gh pr comment 1 --body x)"
assert_eq "shim: graphql read passes" "REAL gh api graphql -f query=query { viewer { login } }" "$(shim gh api graphql -f 'query=query { viewer { login } }')"
assert_eq "shim: graphql mutation blocked" "" "$(shim gh api graphql -f 'query=mutation { addComment(input:{}) { clientMutationId } }')"
assert_eq "shim: read passes" "REAL gh pr view 1" "$(shim gh pr view 1)"
approve 'post it' >/dev/null
assert_eq "shim: comment passes with token" "REAL gh pr comment 1 --body x" "$(shim gh pr comment 1 --body x)"
assert_eq "shim: admin blocked even with tokens" "" "$(shim gh secret set X)"
assert_eq "shim: pr edit blocked with post token" "" "$(shim gh pr edit 1 --body x)"
approve 'apush' >/dev/null
assert_eq "shim: pr edit passes with push token" "REAL gh pr edit 1 --body x" "$(shim gh pr edit 1 --body x)"
reset_tokens
outside_shim=(env -u TMUX -u CLAUDECODE -u AUTO_NEW_DAY_DATE_DIR -u AUTO_NEW_DAY_SWEEP PATH="$GUARDS/bin:$T/realbin:$PATH")
assert_eq "shim: operator shell override works" "REAL gh pr comment 1" "$("${outside_shim[@]}" AUTO_NEW_DAY_APPROVED=1 gh pr comment 1 2>/dev/null)"
assert_eq "shim: operator shell without override blocked" "" "$("${outside_shim[@]}" gh pr comment 1 2>/dev/null)"

# pre-push: token AND checklist inside a dispatched claude window.
git init -q "$T/repo" && git -C "$T/repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
sha=$(git -C "$T/repo" rev-parse HEAD)
pre_push() { (cd "$T/repo" && printf 'refs/heads/x %s refs/heads/x 0000000000000000000000000000000000000000\n' "$sha" | "${shim_env[@]}" AUTO_NEW_DAY_TICKET=ABC-1 "$@" "$GUARDS/hooks/pre-push" origin url >/dev/null 2>&1) && echo pass || echo blocked; }
assert_eq "pre-push: blocked without token" blocked "$(pre_push)"
assert_eq "pre-push: override ignored" blocked "$(pre_push AUTO_NEW_DAY_APPROVED=1)"
approve 'push it' >/dev/null
assert_eq "pre-push: token but no checklist blocked" blocked "$(pre_push)"
jq -n --arg h "$sha" '{head: $h, items: [{name: "tests", pass: true, evidence: "ok"}], operator_approved: ""}' >"$DATE_DIR/dispatch/ABC-1.checklist.json"
assert_eq "pre-push: token and checklist pass" pass "$(pre_push)"
reset_tokens
# --- PermissionRequest: an ask rule must never leave an AUTO window waiting on a dialog ---
# $1=payload, rest=env overrides; prints "<behavior>" or "none" when the hook says nothing.
permission_of() {
  local p=$1
  shift
  run_hook permission "$p" "$@" | jq -r '.hookSpecificOutput.decision.behavior // "none"' 2>/dev/null | grep . || echo none
}
reset_tokens
assert_eq "permission: gh api comments GET allowed" allow "$(permission_of "$(bash_payload "gh api --paginate repos/o/r/pulls/141/comments --jq '.[]|.body' | head")")"
assert_eq "permission: gh api reviews GET allowed" allow "$(permission_of "$(bash_payload 'OWNER=o; gh api "repos/$OWNER/r/pulls/1/reviews"')")"
assert_eq "permission: comment POST denied" deny "$(permission_of "$(bash_payload 'gh api repos/o/r/issues/1/comments -f body=hi')")"
assert_eq "permission: merge denied" deny "$(permission_of "$(bash_payload 'gh pr merge 12 --squash')")"
assert_eq "permission: AskUserQuestion denied" deny "$(permission_of "$(tool_payload AskUserQuestion '{"questions":[]}')")"
assert_eq "permission: ExitPlanMode allowed" allow "$(permission_of "$(tool_payload ExitPlanMode '{"plan":"x"}')")"
approve 'merge it' >/dev/null
assert_eq "permission: merge with operator token allowed" allow "$(permission_of "$(bash_payload 'gh pr merge 12 --squash')")"
reset_tokens
assert_eq "permission: outside AUTO says nothing" none "$(permission_of "$(bash_payload 'gh api repos/o/r/pulls/1/comments')" -u AUTO_NEW_DAY_DATE_DIR AUTO_NEW_DAY_TMUX_SESSION=main)"

assert_eq "pre-push: operator shell override works" pass "$(cd "$T/repo" && printf 'refs/heads/x %s refs/heads/x 0000000000000000000000000000000000000000\n' "$sha" | env -u TMUX -u CLAUDECODE -u AUTO_NEW_DAY_DATE_DIR AUTO_NEW_DAY_APPROVED=1 "$GUARDS/hooks/pre-push" >/dev/null 2>&1 && echo pass || echo blocked)"

finish
