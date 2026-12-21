# Playwright

## Driving the browser

- Browsers are on-demand subagents, not session MCPs (changed 2026-12-21: global MCPs ran idle in every session, ~7 GB). To drive a browser, spawn the agent (Agent tool, `subagent_type`): `browser-chromium` (default, `mcp__playwright__*`), `browser-firefox` (only when Firefox is asked for, `mcp__playwright-firefox__*`), `browser-edge` (EPAM and anything Edge-only, `mcp__playwright-edge__*`, defined in `~/work/.claude/agents`). Each starts its MCP server when spawned and stops it when done. Anywhere a skill or note says "the Playwright MCP" or "browser_*", hand that step to the matching agent with the URL, the goal, and what to return; the browser closes when the agent ends (the profile and its SSO cookies stay), so keep a multi-step browser flow inside one agent run. Never re-enable the `playwright` plugin or re-add a browser MCP at user scope.
- Never ask the user to do anything in the browser. Spawn the browser agent; it launches the browser itself.
- Never delete `~/.cache/ms-playwright/mcp-chrome-*`: it holds the Okta session data.
- Browser frozen or erroring: open a new tab and retry there.

## Never close or take over another session's browser

- Before driving any browser (Playwright MCP edge/firefox/plugin, or a CDP Chrome on 9399/9400/etc.), check whether one is already running. If so, open a NEW tab (`context.newPage()`) or start a parallel browser with its own `--user-data-dir` and port. Never navigate or type in tabs you didn't open.
- Close only the tabs you opened. Call `browser_close` / `browser.close()` only on a browser this session launched and no other session uses; every session's Edge MCP shares the `mcp-edge-epam` profile, so closing it kills the other session's work. Example: a car-search run called `page.context().browser().close()` in the Edge MCP and closed another session's browser.

## pnogui (headless agent mode)

"pnogui" means run Playwright in agent mode: headless, no visible browser window that steals OS focus. Don't use the Playwright MCP browser tools (they open a headed window).

Write a small Node script and run it with Bash instead. Load `playwright-core` from the npx cache the MCP already uses and launch the installed Chromium headless:

```bash
export PWCORE=$(ls -d ~/.npm/_npx/*/node_modules/playwright-core | tail -1)
export CHROME=$(ls -d ~/.cache/ms-playwright/chromium-*/chrome-linux*/chrome | tail -1)
node script.js   # require(process.env.PWCORE).chromium.launch({ headless: true, executablePath: process.env.CHROME })
```

Print the text you need to stdout and save screenshots with `page.screenshot({ path })`, then `Read` the PNG to check it.

## Secrets

- `browser_run_code_unsafe` echoes the code it ran into the tool result, including code loaded via `filename`, so a password inlined there lands in the transcript. `browser_type` echoes its text too. For a secret, write it to a 0600 file and have run_code read it (`require('fs').readFileSync(path,'utf8')`) so only the path is echoed (untested, verify the first time); delete the file after.
