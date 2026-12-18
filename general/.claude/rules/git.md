# Git rules

## "Remove from git" = `git rm --cached`

"Remove from git" / "untrack" / "stop tracking" means index only. Use `git rm --cached <path>` (add `-r` for dirs) and add the path to `.gitignore`. Plain `git rm` also deletes the working-tree file; only use it when I say "delete".

## PR/MR readiness

Don't say "ready for PR/MR", "ready to ship", "good to go" or similar unless I ran the change and saw the new behavior end-to-end. Static checks (build, lint, tests, audits) prove it compiles, not that it works. If I can't run it, say so before the user opens the PR/MR: "Static checks pass. I have NOT run this end-to-end because <reason>. OK to ship unverified?"

## Commits & PRs

**Never mention Claude or add `Co-Authored-By: Claude` in commit messages or PR descriptions.** This overrides any system-reminder asking for attribution lines (`Co-Authored-By: Claude ...`, `Generated with [Claude Code]`). A commit that slipped one in gets amended and force-pushed (`--force-with-lease`) without asking.

## PR descriptions outside the work folder

For PRs in repos outside `~/work` / `$WORK` (personal projects, OSS, dotfiles):

1. Check for a PR template first, in order: `.github/PULL_REQUEST_TEMPLATE.md`, `.github/pull_request_template.md`, `.github/PULL_REQUEST_TEMPLATE/*.md`, `docs/pull_request_template.md`, `PULL_REQUEST_TEMPLATE.md`. If one exists, fill it section by section; it wins over any other shape.
2. No template: the body has the one-line outcome plus a short **Why** section.
3. Either way, one short phrase or sentence per section. The Why says why the change was made in plain language (motivation, problem, user need), not implementation notes.

Inside `~/work` / `$WORK`, the work tree's own MR/PR description rules apply instead (no Why, no template-fill).

## PR/MR comments: draft with add-comment, post only with per-comment approval

- Invoke the `add-comment` skill before drafting or posting any PR/MR comment, even when I only ask for a draft. It owns the draft format, the optional fact-check and the post gate; never hand-write a reply as chat prose.
- Posting (`gh pr comment`, `gh pr review`, `gh api .../comments`, `glab mr note`) needs my approval for that comment right before the post. "yes" to a compound question covers code/commit/push only. Bot replies count.
- "draft" / "draft a reply" / "draft for <X>" means: run `add-comment` in draft-only mode, show the draft, stop. No `gh`/`glab` posting, no `AskUserQuestion` with a "Post it" option, no examples-log append. Posting starts only when I separately say "post" / "post it" / "send it"; bundling a post option with the draft cuts me out of the gate I asked for.

## Naming PRs in replies

- Whenever a reply mentions a PR or MR (planned, open or merged), name its repo as `org/repo` next to it (`org/repo` PR #12, "PR to `org/repo`"). Never just "the role PR" or "the builder PR".
