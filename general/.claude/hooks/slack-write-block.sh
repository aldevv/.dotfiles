#!/usr/bin/env bash
# PreToolUse hook. Blocks Slack write operations (posting messages, creating
# canvases) no matter which CLI or MCP wrapper is used. Read-only Slack
# access (search, history, thread replies, user/channel lookups, channel
# downloads) stays allowed.
set -euo pipefail

# shellcheck source=lib/events.sh
. "$HOME/.claude/hooks/lib/events.sh"

input=$(cat)
tool_name=$(jq -r '.tool_name // ""' <<<"$input")
cmd=$(jq -r '.tool_input.command // ""' <<<"$input")
session_id=$(jq -r '.session_id // ""' <<<"$input")

REASON="Slack write operations are forbidden (posting messages, creating canvases). Read-only Slack access (search, history, lookups, downloads) is fine."

# Web API methods that only read. Any other slack.com/api/<method> call is denied.
READ_API_METHODS='^(search\.[a-z]+|conversations\.(history|replies|info|list|members)|users\.(info|list|lookupByEmail|conversations|profile\.get|getPresence)|reactions\.(get|list)|files\.(info|list)|pins\.list|bookmarks\.list|auth\.test|team\.info|bots\.info|emoji\.list|usergroups\.(list|users\.list))$'
# CLI subcommands that write, in kebab, camel or dotted form.
CLI_WRITE='chat[-.]?(post|update|delete|schedule|me)|chatpostmessage|reactions[-.]?(add|remove)|canvases|files[-.]?(upload|delete)|pins[-.]?(add|remove)|bookmarks[-.]?(add|edit|remove)|reminders[-.]?add|conversations[-.]?(create|invite|kick|archive|rename|set|join|leave|open|close|mark)|usergroups[-.]?(create|update|disable)'
# Tool names that only read: anchored, so a write tool with "reply" or "info" in its name no longer passes.
MCP_READ='^slack_(search_[a-z_]+|read_[a-z_]+|list_channel_members|list_channels|list_users|get_reactions|get_user[a-z_]*|lookup_[a-z_]+|conversations_(history|replies|info|list)|users_(info|list|lookup[a-z_]*))$'

deny() {
  log_event slack-write-block "$1" "$session_id"
  jq -c -n --arg reason "$REASON" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
  exit 0
}

# File content written through a heredoc, and quoted text such as a commit message,
# isn't a command. Drop both, except quoted slack.com/api URLs, before matching.
invoked_text() {
  perl -e '
    local $/; my $s = <STDIN>; my @out; my $end;
    for my $line (split /\n/, $s) {
      if (defined $end) { $end = undef if $line =~ /^\s*\Q$end\E\s*$/; next; }
      $end = $1 if $line =~ /<<-?\s*["\x27]?(\w+)["\x27]?/;
      push @out, $line;
    }
    $s = join "\n", @out;
    $s =~ s/"(?:[^"\\]|\\.)*"|\x27[^\x27]*\x27/ my $q = $&; $q =~ m{slack\.com\/api\/} ? $q : " " /ge;
    print $s;
  ' <<<"$cmd"
}

bash_writes_slack() {
  grep -qi 'slack' <<<"$cmd" || return 1
  local text
  text=$(invoked_text)
  grep -qiE "slack[[:space:]].*($CLI_WRITE)" <<<"$text" && return 0
  local method
  while read -r method; do
    [[ -n "$method" ]] || continue
    grep -qE "$READ_API_METHODS" <<<"$method" || return 0
  done < <(grep -oE 'slack\.com/api/[A-Za-z.]+' <<<"$text" | sed 's#.*/api/##')
  return 1
}

if [[ "$tool_name" == "Bash" ]]; then
  bash_writes_slack && deny "bash: ${cmd:0:200}"
  exit 0
fi

# MCP gateways dispatch every provider through one generic execute tool, so its name never
# says "slack"; judge the dispatched tool name instead.
if [[ "$tool_name" == mcp__*execute_tool ]]; then
  inner=$(jq -r '.tool_input.tool_name // ""' <<<"$input")
  grep -qi 'slack' <<<"$inner" || exit 0
  if [[ "$inner" == "slack_send_message" && "${MY_NOTIFICATIONS_SLACK_REPLY:-}" == "1" ]]; then
    exit 0
  fi
  grep -qiE "$MCP_READ" <<<"$inner" || deny "mcp-gateway: $inner"
  exit 0
fi

# A native Slack MCP server's tools show up as mcp__<server>__<toolName>.
# Default-deny unless the tool name is on the read list.
if [[ "$tool_name" == mcp__* ]] && grep -qi 'slack' <<<"$tool_name"; then
  # my-notifications' slack-reply sets this on the headless claude it runs to post a
  # phone reply I already confirmed with the Send button. Only that one tool is let through.
  if [[ "$tool_name" == "mcp__claude_ai_Slack__slack_send_message" && "${MY_NOTIFICATIONS_SLACK_REPLY:-}" == "1" ]]; then
    exit 0
  fi
  short_name="${tool_name##*__}"
  grep -qiE "$MCP_READ" <<<"$short_name" || deny "mcp: $tool_name"
fi

exit 0
