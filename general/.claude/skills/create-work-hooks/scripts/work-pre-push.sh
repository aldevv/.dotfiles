#!/usr/bin/env bash
# PreToolUse hook (Bash) for the work pre-push gate. A cheap text check here keeps every other
# Bash call fast; the real command parsing lives in work-pre-push.py.
input=$(cat)
# Drop the path fields first, so a cwd like .../create-work-hooks doesn't send every call to python.
if [[ "${WORK_HOOKS_CHILD:-}" != "1" ]]; then
	sed -E 's/"(cwd|transcript_path)":"[^"]*"//g' <<<"$input" | grep -qE 'push|create' || exit 0
fi
if ! command -v python3 >/dev/null; then
	printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked: python3 is missing, so the work pre-push gate cannot run."}}'
	exit 0
fi
exec python3 "$(dirname "$0")/work-pre-push.py" <<<"$input"
