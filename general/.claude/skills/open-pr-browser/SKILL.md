---
name: open-pr-browser
description: Open a pull request (or GitLab merge request) in the browser; no argument means the current branch, or pass a PR/MR number, URL or branch. Use on "/open-pr-browser", "open the PR", "open my PR in the browser", "open the MR". Read-only, never creates, edits or comments. Do NOT use to create a PR (gh pr create), list status (my-prs), or read comments (show-comments).
argument-hint: '[<pr number | url | branch>]'
---

# open-pr-browser

Open the PR in the default browser and stop. One command, no questions.

1. An argument that is already a URL: `xdg-open "<url>"` (macOS: `open "<url>"`).
2. Otherwise pick the CLI from the `origin` remote: `gitlab` in the URL → `glab mr view <arg> --web`, else `gh pr view <arg> --web`. With no argument, leave `<arg>` out so it uses the current branch.
3. Reply with one line: the PR URL that opened (`gh pr view <arg> --json url --jq .url`).

If no PR exists for the branch, say so in one line with the branch name. Don't offer to create one.
