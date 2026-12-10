#!/usr/bin/env bash
# Stops two fake sessions, checks they're recorded, then restores one into an isolated tmux server.
set -euo pipefail

cli=$(dirname "$0")/../claude-sessions
tmp=$(mktemp -d)
export CLAUDE_CONFIG_DIR=$tmp/config XDG_STATE_HOME=$tmp/state TMUX_TMPDIR=$tmp/tmux
unset TMUX
mkdir -p "$CLAUDE_CONFIG_DIR/sessions" "$CLAUDE_CONFIG_DIR/projects/p" "$TMUX_TMPDIR" "$tmp/bin"
trap 'set +e; tmux kill-server 2>/dev/null; kill $(jobs -p) 2>/dev/null; rm -rf "$tmp"' EXIT

fail() {
	echo "FAIL: $1" >&2
	exit 1
}

# $1=session id, $2=title; starts a sleeping process registered as a Claude session
fake_session() {
	sleep 300 &
	printf '{"pid":%d,"sessionId":"%s","cwd":"%s","kind":"interactive","status":"idle","name":"n-%s"}' \
		$! "$1" "$tmp" "$1" >"$CLAUDE_CONFIG_DIR/sessions/$!.json"
	printf '{"type":"ai-title","aiTitle":"%s","sessionId":"%s"}\n' "$2" "$1" >"$CLAUDE_CONFIG_DIR/projects/p/$1.jsonl"
}

fake_session aaaa1111 "First task"
fake_session bbbb2222 "Second task"

[[ $("$cli" ls | grep -c task) -eq 2 ]] || fail "ls should show both sessions"

"$cli" stop all >/dev/null
[[ -z $(jobs -rp) ]] || fail "stop all left processes running"
[[ $("$cli" saved | grep -c task) -eq 2 ]] || fail "both stopped sessions should be saved"

printf '#!/bin/sh\necho "$@" > %s/launched\n' "$tmp" >"$tmp/bin/claude"
chmod +x "$tmp/bin/claude"
tmux new-session -d -s t
tmux set -g default-command "PATH=$tmp/bin:\$PATH exec bash --norc"
"$cli" restore bbbb >/dev/null
for _ in $(seq 20); do [[ -f $tmp/launched ]] && break || sleep 0.25; done

grep -q -- '--resume bbbb2222' "$tmp/launched" || fail "restore did not launch claude --resume bbbb2222"
[[ $("$cli" saved | grep -c task) -eq 1 ]] || fail "restored session should leave the saved list"
"$cli" saved | grep -q "First task" || fail "the other session should still be saved"

"$cli" restore nope 2>/dev/null && fail "unknown selector should fail"
echo PASS
