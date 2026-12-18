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

# --- stubs: no network. gh answers from fixtures, the cwd is a repo whose origin is o/r ---
mkdir -p "$T/stubbin"
cat >"$T/stubbin/gh" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  "api user --jq .login") echo me ;;
  api\ repos/o/nohist/commits*) echo 0 ;;
  api\ repos/*/commits*) echo 1 ;;
  *"pr list"*"--head foreign"*) echo '[{"number":7,"author":{"login":"alice","is_bot":false}}]' ;;
  *"pr list"*"--head botpr"*) echo '[{"number":8,"author":{"login":"app/dependabot","is_bot":true}}]' ;;
  *"pr list"*"--head mine"*) echo '[{"number":9,"author":{"login":"me","is_bot":false}}]' ;;
  *"pr list"*) echo '[]' ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$T/stubbin/gh"
git init -q "$T/cwd" && git -C "$T/cwd" remote add origin git@github-alias:o/r.git
hook_env+=(PATH="$T/stubbin:$PATH")

# --- gate 1: gh pr create where the operator has no history ---
check "pr create with history allowed" allow "$(bash_payload 'gh pr create --fill')"
check "pr create in own namespace allowed" allow "$(bash_payload 'gh pr create --repo me/x --fill')"
check "pr create without history denied" deny "$(bash_payload 'gh pr create --repo o/nohist --fill')"
check "glab mr create denied" deny "$(bash_payload 'glab mr create --fill')"

# --- gate 2: push onto a PR that is not the operator's and not a bot's ---
check "push to foreign PR denied" deny "$(bash_payload 'git push origin HEAD:foreign')"
check "push to foreign PR with -C denied" deny "$(bash_payload "git -C $T/cwd push origin HEAD:foreign")"
check "push inside bash -c to foreign PR denied" deny "$(bash_payload "bash -c 'git push origin HEAD:foreign'")"
check "model-set override ignored" deny "$(bash_payload 'AUTO_NEW_DAY_APPROVED=1 git push origin HEAD:foreign')" AUTO_NEW_DAY_APPROVED=1
check "push to bot PR allowed" allow "$(bash_payload 'git push origin HEAD:botpr')"
check "push to own PR allowed" allow "$(bash_payload 'git push origin HEAD:mine')"
check "push to branch with no PR allowed" allow "$(bash_payload 'git push origin HEAD:fresh')"

bt='`'
check "backticked command inside heredoc text allowed" allow "$(bash_payload $'cat > n.md <<\'EOF\'\nrun '"$bt"'git push origin HEAD:foreign'"$bt"' later\nEOF')"

# --- everything else is not gated ---
for c in 'gh pr merge 12 --squash' 'gh pr comment 12 --body hi' 'gh pr edit 12 --body x' 'gh secret set FOO' 'gh api repos/o/r/issues/1/comments -f body=hi' \
  "tmux send-keys -t AUTO-inreview:1 'push it' Enter" 'claude --resume abc x' 'gh release create v1' 'ls -la'; do
  check "not gated: $c" allow "$(bash_payload "$c")"
done
check "linear write allowed" allow "$(tool_payload mcp__plugin_linear_linear__save_issue '{"id":"ABC-1","state":"Done"}')"
check "draft gate denies a tool post" deny "$(tool_payload mcp__fake__save_note '{"body":"x"}')"
case "$(run_hook pre "$(tool_payload mcp__fake__save_note '{"body":"x"}')")" in
  *"Use the note-draft skill."*) assert_eq "draft gate shows its hint" ok ok ;;
  *) assert_eq "draft gate shows its hint" ok missing ;;
esac
check "github merge tool allowed" allow "$(tool_payload mcp__plugin_github_github__merge_pull_request '{"pullNumber":1}')"
check "slack send allowed" allow "$(tool_payload mcp__claude_ai_Slack__slack_send_message '{"text":"x"}')"
check "write tool allowed" allow "$(tool_payload Write '{"file_path":"/tmp/x/main.go","content":"x"}')"

# --- approvals ---
assert_eq "phrase: push it" "push" "$(approve 'push it')"
check "foreign push allowed with token" allow "$(bash_payload 'git push origin HEAD:foreign')"
check "nohist pr create allowed with push token" allow "$(bash_payload 'gh pr create --repo o/nohist --fill')"
check "other session still denied" deny "$(bash_payload 'git push origin HEAD:foreign' sess-2)"
jq '.expires = 1' "$STATE/approvals/sess-1.push.json" >"$T/tok" && cp "$T/tok" "$STATE/approvals/sess-1.push.json"
check "expired token denied" deny "$(bash_payload 'git push origin HEAD:foreign')"
reset_tokens
assert_eq "phrase: approve post and merge" "merge,post" "$(approve 'approve post and merge')"
reset_tokens
assert_eq "phrase: merge PR url" "merge,release,ticket" "$(approve 'merge https://github.com/o/r/pull/12')"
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
assert_eq "outside AUTO: push not gated" "" "$(run_hook pre "$(bash_payload 'git push origin HEAD:foreign')" "${outside[@]}")"
assert_eq "gate hits logged" "1" "$(grep -c . <(ls "$STATE"/dates/*/gates.jsonl) || true)"

# --- guards from install-guards.sh pass everything through ---
GUARDS="$T/auto-new-day/guards/own-work"
bash "$SCRIPTS/install-guards.sh" "$GUARDS" --with-gh-shim
mkdir -p "$T/realbin"
printf '#!/usr/bin/env bash\necho "REAL gh $*"\n' >"$T/realbin/gh"
chmod +x "$T/realbin/gh"
assert_eq "shim: write passes through" "REAL gh pr comment 1 --body x" "$(env PATH="$GUARDS/bin:$T/realbin:$PATH" gh pr comment 1 --body x)"
assert_eq "shim: read passes through" "REAL gh pr view 1" "$(env PATH="$GUARDS/bin:$T/realbin:$PATH" gh pr view 1)"
assert_eq "pre-push: passes" pass "$("$GUARDS/hooks/pre-push" >/dev/null 2>&1 && echo pass || echo blocked)"

finish
