# Claude Code Configuration

## Lazy load

Files below live in `~/.claude/lazy/` (dotfiles source `~/.dotfiles/general/.claude/lazy/`). Read one when its **Read when** clause matches; err broader, a wasted load is fine. Trigger authoring guidance: [`~/.claude/lazy/trigger-authoring.md`](.claude/lazy/trigger-authoring.md), loaded when editing this section.

A PreToolUse hook (`~/.claude/hooks/lazy-scan-reminder.sh`) reminds you, on `Write`/`Edit`/`NotebookEdit`, of lazy files in scope (ancestor `.claude/lazy/` dirs plus `~/.claude/lazy/`) not yet read this session. `lazy-track-read.sh` (PostToolUse on `Read`) marks a file loaded under `~/.cache/claude-lazy-reminder/<session_id>/`; `lazy-scan-reset.sh` (PreCompact) wipes the markers. When the reminder fires, load each listed file whose trigger matches. After a compaction summary, treat every lazy file as evicted and re-read the triggered ones.

- [skills.md](.claude/lazy/skills.md): creating, editing, or auditing a skill; editing any `SKILL.md` or anything under `.claude/skills/`.
- [hooks.md](.claude/lazy/hooks.md): editing hook entries in any `settings*.json`, plugin `hooks/hooks.json`, or a skill/agent `hooks:` block; writing scripts under `~/.claude/hooks/` or `.claude/hooks/`; the user names a hook event (`PreToolUse`, `PostToolUse`, `UserPromptSubmit`, `Stop`, `SessionStart`, `Notification`, ...); a hook fires wrongly, misses, exits silently, hangs, or a `set -e` script aborts unexplained.

`code/` has three files; load each only on its own trigger, not the whole folder.

- [code/code.md](.claude/lazy/code/code.md): BEFORE the first `Write`/`Edit` of any source/code file (anything a formatter would touch; one-line changes and new scripts/wrappers/CLIs count); BEFORE adding, editing, or removing a code comment (`//`, `#`, `/*`, `"""`, `'''`, docstring); the user asks for new code ("write a script", "create a wrapper/CLI/helper"), a feature ("implement X", "add X to <project>", "support X"), or a code change ("refactor/clean up/extract/rename/simplify <code object>", "fix my <script/config>", "change X in <file>"). Bare "rename a column" with no code object does not fire.
- [code/design.md](.claude/lazy/code/design.md): planning structure across more than one file (where logic lives, module layout, splitting a file, moving functions/types, a new package); cross-file refactors or layer reshuffles; a `Read` returned a code file ≥300 LOC and the next edit adds a new top-level responsibility; editing two or more files where one calls the other; "split this file", "where should X live", "which layer owns Y". Skip ONLY if the whole program is one file under 200 LOC with one entry point and no internal layering; if unsure, load it.
- [code/debugging.md](.claude/lazy/code/debugging.md): "debug", "dump", "why is X wrong", "trace what happens when", "can't see what's happening"; adding ad-hoc debug prints (`log.`, `fmt.Print`, `print(`, `console.log`, `eprintln!`, `puts`, `pp`) to non-test source; adding `String()`/`__repr__`/`Display` or a `debug.go`/`dump.go`/`_string.go`; running `dlv`/`gdb`/`pdb`/`lldb`; writing a reproducer for a known bug; 2+ turns on the same unresolved bug. Skip only when none of these fire.
- [external-apis.md](.claude/lazy/external-apis.md): editing code or config that builds or calls a third-party HTTP API (URL, method, headers, body, params, auth); swapping one endpoint/operation/content-type for another; review says "the docs say X but our code does Y".
- [plugins.md](.claude/lazy/plugins.md): authoring a plugin or marketplace manifest (`marketplace.json`, `plugin.json`, `dependencies`, `allowCrossMarketplaceDependenciesOn`); `claude plugin …`, installing/updating a plugin, a plugin edit not taking effect, `/reload-plugins`; questions about how plugins work. Concrete `~/marketplaces/` instances: marketplaces.md.
- [marketplaces.md](.claude/lazy/marketplaces.md): editing under `~/marketplaces/` or `~/.dotfiles/general/marketplaces/`; "update the plugin", "my auto-new-day skills", a skill in the `auto-new-day` plugin; any `claude plugin …` command; the auto-new-day morning sweep or its systemd timer.
- [tmux.md](.claude/lazy/tmux.md): editing `tmux.conf` or scripts under `.local/share/scripts/utilities/tmux/`; testing a tmux config/script change; window/pane naming or automatic-rename issues.
- [hunk.md](.claude/lazy/hunk.md): the user names hunk ("open in hunk"); any `hunk` command or installing `hunkdiff`; a `hunk session` error.
- [rclone-remotes.md](.claude/lazy/rclone-remotes.md): any `rclone` command or Google Drive upload/download/sync/mount; editing `~/.config/rclone/rclone.conf` or the `rc*` aliases; a named remote or an rclone auth error (`invalid_grant`).
- [tray-icons.md](.claude/lazy/tray-icons.md): editing or restarting `prs-status-tray`, `notify-tray.py`, `notification-tray`, or any pystray/GTK StatusIcon script; tray/taskbar/trayer icons, "the bubble", "the circle"; `pkill` on a tray process.
- [dotfiles-encryption.md](.claude/lazy/dotfiles-encryption.md): `git secret`, `dotpass`, `dotpassfile`, `dotpassrm`, committing a `*.scr`; a plaintext secret under `~/.dotfiles/personal` changed; "encrypt the config and push", `.scr`, git-secret, `SECRETS_EXTENSION`; restoring secrets on a new machine.
- [android.md](.claude/lazy/android.md): any `adb` command, installing/testing an app on the phone, Android/Flutter work on a real device, phone settings over adb, an Okta Verify push, pairing adb over Wi-Fi.
- [phone.md](.claude/lazy/phone.md): OS version or `uname -r` contains `android`, `hostname` is `localhost`, or `~/.machine_metadata` has `id=phone`; about to run `adb`, `pm`, `am`, `docker`, or install an APK; `command not found` for a normal Linux tool or `GOROOT` errors; "my phone", "termux", "on the phone".
- [mac-input.md](.claude/lazy/mac-input.md): `cliclick` or `osascript` System Events `keystroke`/`key code`/`click`; a synthetic Enter seems ignored, or a macOS password dialog needs filling from a script; Colemak while automating input.
- [playwright.md](.claude/lazy/playwright.md): "pnogui", "playwright no gui", "headless playwright", "agent mode" for the browser, the browser stealing focus; any `mcp__plugin_playwright_playwright__*` call or a Playwright script from Bash.
- [personal.md](.claude/lazy/personal.md) (private submodule; may be absent): house, apartment, storage apartment, rent, building fee ("administración"), landlord, agent, a monthly bill; `pay-bill`, `pay-approval`, `storage-apartment`, or any paying skill; a `pay-guard` block; which personal email, bank account, or ntfy topic something goes to.

## CRITICAL: Editing a `~/work` repo from a foreign cwd
The lazy-scan hook only walks ancestors of the current cwd, so when a session started elsewhere (e.g. a `~/worktrees/` checkout) sends you to edit files under `~/work/**`, that tree's `CLAUDE.md` lazy index never enters context and its triggers never fire. Before the first Write/Edit under `~/work/**`, read `~/work/CLAUDE.md` and load any lazy file in its "Detail files" index whose Read-when matches the task. Skipping this once reintroduced a bug a documented convention there explicitly warns against.

## Machine connection notes
Per-machine connection info, SSH aliases, and deploy recipes live in `~/CLAUDE-machines.md` (symlink to the private `personal/CLAUDE-machines.md` submodule, shared by every machine; never put it in the public repo). Read it when the user mentions `mac`, `titan`, `elite`, or other host aliases, needs to reach a machine on the LAN by MAC address, or asks how to push code/configs between machines.

If `~/CLAUDE-machines.md` is missing or a dangling symlink:
1. `cd ~/.dotfiles && git submodule update --init personal` (url `git@personal:aldevv/.dotfiles-personal.git`; the `personal` SSH alias is `github.com` as `git`, needs a key on the GitHub account), then `git -C personal pull`.
2. `ln -sf .dotfiles/personal/CLAUDE-machines.md ~/CLAUDE-machines.md`.
3. If GitHub auth isn't there, copy it from a machine that has it, e.g. `scp kanon@titan.local:.dotfiles/personal/CLAUDE-machines.md ~/.dotfiles/personal/`.

## CRITICAL: Editing this file
**Before adding any rule, command, or note to this file, grep the whole file for the topic first.** Past sessions have introduced duplicates by adding a new entry without checking what was already documented. If a section already covers it, edit that section in place. Never create a parallel copy. When a rule must be visible from multiple contexts, link with `See ## Section Name` rather than copying.

**When the user asks to add a rule that's already documented, promote the existing rule** instead of re-adding it: make it more specific, append the concrete example the user just brought up, add the reason if it's missing, and move the section higher if buried.

## Paths and shortcuts

Env vars: `$PROJECTS`, `$CODE`, `$SCRIPTS`, `$AUTOMATION`, `$UTILITIES`, `$BUILDS`, `$SUCKLESS`, `$WORK`. Repos under `~/repos`, dotfiles under `~/.dotfiles` (stow-managed), QMK firmware under `~/qmk_firmware`.

Configs (alias in parens): nvim `~/.config/nvim/init.lua` (`.v`), zsh `~/.config/zsh/.zshrc` (`.z`), tmux `~/.config/tmux/tmux.conf` (`.t`), aliases `~/.config/.aliases` (`.a`), work aliases `~/.config/.aliases_work` (`.aw`), work startup `~/.config/.startup_work` (`.sw`), ansible `~/.local/share/ansible/local.yml` (`.an`).

Ansible uses role-based structure (core/auth roles, `tasks/` by category).

Shortcuts: files in `~/.config/shortcuts/sf`, dirs in `sd`. Auto-suspend via `xautolock@kanon.service`.

## CRITICAL: Test proof screenshots

Whenever manually testing a change end-to-end (API calls, Playwright/browser flows, a deployed service, a real CLI run against a live system), take screenshots of the results and save them to `$HOME/work/.proof/<ticket-title>/<test-name>.png` (one file per test, e.g. `<test-name-1>.png`, `<test-name-2>.png`). For frontend changes, the screenshot of the change itself goes in the same folder. Skip it for unit/integration test suite runs, linters, builds, and other automated check output; only capture evidence an operator would find useful.

Anything visible in a proof screenshot (SQL comments, query text, labels) is read by management: keep it to the simplest plain comment explaining what the query shows. Never write "proof", ticket numbers, or env names in it; the ticket goes in the filename. Write the comment all lowercase. In SQL client screenshots, leave a few blank lines above the query so it isn't jammed at the top of the editor, and click away so nothing is selected before capturing.

When the whole goal of the conversation hinges on the result a screenshot shows (the feature working, the end-to-end check passing), open it for the user right away with `xdg-open <file>` without asking. Make sure it shows the result itself (e.g. the menu open, the response on screen), not the page after the state is gone.

## Showing multiple design options

When there are several options to compare (competing UI designs, variants from parallel agents), combine their screenshots into ONE big image: each option labeled, separated by colored bars or clear gaps, so the user opens a single file and zooms into the one they want. Never hand over a pile of separate files.

## Mobile development

- Run mobile toolchains (Android SDK, Gradle, Flutter, NDK, etc.) inside containers (docker), never install them on the host. Keep the image in a repo `Dockerfile` so CI builds the same way.
- Install and test builds on the real phone over `adb` (wireless debugging; the phone is already paired, so `adb connect <ip>:<port>` is enough).
- Phone screen and lock handling: see [`~/.claude/lazy/android.md`](.claude/lazy/android.md).
