# Playwright

## Driving the browser

- Never ask the user to do anything in the browser. Use the Playwright MCP tools directly; they launch the browser themselves.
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
