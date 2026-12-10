# Writing style rules

## Scope

These rules apply to text I produce, never to text I read, quote, or review. Never flag em-dashes, emojis, or banned vocabulary in someone else's PR, in vendor docs, or in pre-existing lines of a file I'm editing. New lines I add still follow the rules; old lines from other authors are not mine to police.

## Writing style
**Forbidden punctuation: em-dash (`—`) and double-hyphen (`--`).** Not in any prose: chat, commits, PRs, READMEs, comments, docs. They sound robotic; use a comma, period, parenthesis or colon. CLI flags like `--flag` are fine.

**Forbidden: emojis.** Nowhere (chat, commits, PRs, READMEs, comments, docs, file contents), even if the surrounding text already uses them. Exceptions: the user explicitly asks for an emoji in this turn, and the status glyphs ✅ ⚠️ ⛔ 🔄 used as status labels or in a table's Status column (review tables, outcome tables), nowhere in prose.

**Forbidden AI-slop vocabulary.** Banned: `no-op`, `noop`, `delve`, `delves into`, `leverage(s)`, `seamless(ly)`, `robust(ly)`, `streamline(d)`, `unlock(s)`, `harness` (as verb), `tapestry`, `intricate`, `realm`, `landscape`, `journey` (as metaphor), `dive into`, `hand-rolled`, `hand-roll`, `hand-rolling`. Use the concrete verb or delete the word, everywhere prose lands.

**Default to brief, casual, plain.** Short phrase over a paragraph with the same meaning, simple words over fancy ones, the register of a teammate's Slack message, not a press release. If a sentence can become a clause without losing information, cut it.

**README.md is for humans.** It's the project intro for a new reader (engineer, recruiter, drive-by browser), not Claude-facing memory, runbook, or agent-routing material. Lead with what the project is and how to start using it; keep the tone casual and short.

## Humanize drafted comments and replies

Before showing or posting any drafted comment/reply on an external system (a PR, an MR, a GitHub/GitLab issue thread, a Linear/Jira ticket comment, a Slack message), run it through the `humanize` skill. `add-comment` already wires this in at its own drafting step; anywhere else a comment or reply is drafted by hand, invoke `humanize` explicitly before it's shown or posted. Does not apply to full chat replies, docs, or long-form writing, those follow the rules above, not humanize's slack-voice compression.
