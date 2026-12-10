# Slack rules

## No Slack write operations

**With any Slack access (MCP server or CLI wrapper), never write.** No posting, thread replies, scheduled messages, canvas create/edit, reactions, new conversations, or anything else that changes workspace state. A Slack write is outward-facing and can't be reliably unsent; it is never authorized as a side effect of a task.

Reads stay allowed: searching messages/files, channel history, thread replies, listing/looking up channels and users, reading canvases/files.

Slack MCP: forbidden are `slack_send_message`, `slack_send_message_draft`, `slack_schedule_message`, `slack_create_canvas`, `slack_update_canvas`, `slack_create_conversation`, `slack_add_reaction` and any tool that posts, sends, schedules, creates, edits, deletes or reacts. Allowed: `slack_search_*`, `slack_read_*`, `slack_list_channel_members`, `slack_get_reactions`.

The `slack-write-block.sh` hook enforces this (denies matching Bash commands and any `mcp__*slack*` call that doesn't look read-only), but the rule holds on machines without it. If a task seems to need a Slack write, stop and ask me to send it myself.

## Exception: my-notifications replies

Approved: writes from the `my-notifications` repo (`aldevv/my-notifications`), i.e. `slack-reply` posting a message I confirmed by tapping Send on the phone, as a thread reply (`th:`), DM (`dm:`) or channel message (`ch:`):
- G (Mac): `slack-reply g` posts through `sofi-mcp-cli`.
- C (titan): `slack-reply c` runs headless `claude -p` with `MY_NOTIFICATIONS_SLACK_REPLY=1`, which `slack-write-block.sh` lets through for `mcp__claude_ai_Slack__slack_send_message` only.
- E (elite): `slack-reply e` posts through Slack's web API in its own signed-in headless browser (plain script, no Claude or MCP).

Also approved: running `slack-reply` (or its test chain) to test a reply to my own self-DM when I ask. Never post with `sofi-mcp-cli` directly or set `MY_NOTIFICATIONS_SLACK_REPLY` in an interactive session to get around the hook.

**If you are the headless run `slack-reply c` started** (your system prompt says so, you have no shell, and your only tools are `slack_send_message` plus Slack reads), you ARE the approved path: post the confirmed message exactly as instructed, as a thread reply or new message per the prompt.

Also allowed: a channel I allowlisted for bot requests in a work-scope rules file (the work tree's lazy Slack notes). Post a request to that channel's bot only with the exact text I approved; no replies to people, reactions, edits or other channels.
