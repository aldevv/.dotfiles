---
name: open-pr
description: Open a pull request (or GitLab merge request) in the browser. With no argument, opens the PR for the current branch; also takes a PR/MR number, URL or branch name. Triggers on "/open-pr", "open the PR", "open my PR in the browser", "show me the PR in the browser", "open the MR". Read-only: it never creates, edits or comments on a PR. To create one use `gh pr create`; to list PR status use `my-prs`; to read comments use `show-comments`.
argument-hint: '[<pr number | url | branch>]'
---

# open-pr

Open the PR in the default browser and stop. One command, no questions.

1. An argument that is already a URL: `xdg-open "<url>"` (macOS: `open "<url>"`).
2. Otherwise pick the CLI from the `origin` remote: `gitlab` in the URL → `glab mr view <arg> --web`, else `gh pr view <arg> --web`. With no argument, leave `<arg>` out so it uses the current branch.
3. Reply with one line: the PR URL that opened (`gh pr view <arg> --json url --jq .url`).

If no PR exists for the branch, say so in one line with the branch name. Don't offer to create one.
