# Claude Code Configuration

## Lazy load

Files in the list below are read on demand when their `**Read when:**` clause matches the current context. A wasted load is fine; a silently-missed load is not, so err broader on a match. Lazy files live in a sibling `.claude/lazy/` directory (here: `~/.claude/lazy/`, dotfiles source `~/.dotfiles/general/.claude/lazy/`). Authoring guidance for triggers lives in [`~/.claude/lazy/trigger-authoring.md`](.claude/lazy/trigger-authoring.md), loaded when editing a Lazy load section.

A PreToolUse hook (`~/.claude/hooks/lazy-scan-reminder.sh`) fires before every `Write`/`Edit`/`NotebookEdit` and injects a reminder listing the lazy files still unloaded this session. State lives at `~/.cache/claude-lazy-reminder/<session_id>/`, one marker file per loaded lazy file. The reminder skips itself once every lazy file in scope (ancestor walk of `.claude/lazy/` from cwd plus `~/.claude/lazy/`) has a marker. Markers are dropped by a PostToolUse hook on `Read` (`~/.claude/hooks/lazy-track-read.sh`) whenever Claude reads a file under any `.claude/lazy/`. A PreCompact hook (`~/.claude/hooks/lazy-scan-reset.sh`) wipes the session's marker directory, so the next edit after the compaction summary re-fires the reminder with the full unloaded set.

When the reminder fires: for each listed file, check its **Read when** clause in the relevant CLAUDE.md and load it if the trigger fires on the current work. After a compaction summary, treat every lazy file as evicted and re-read every triggered file, the summary preserves the *fact* of reading, not the content.

- [`~/.claude/lazy/skills.md`](.claude/lazy/skills.md). **Read when** any of:
  - creating, editing, or auditing a skill
  - editing any `SKILL.md` file or anything under a `.claude/skills/` directory

- [`~/.claude/lazy/hooks.md`](.claude/lazy/hooks.md). **Read when** any of:
  - editing hook entries in any `settings.json` / `settings.local.json` / plugin `hooks/hooks.json`
  - editing the `hooks:` block in a skill or agent frontmatter
  - writing or editing any script under `~/.claude/hooks/` (or a project-local `.claude/hooks/`)
  - the user mentions a Claude Code hook event by name (`PreToolUse`, `PostToolUse`, `UserPromptSubmit`, `Stop`, `SessionStart`, `Notification`, etc.)
  - diagnosing a Claude Code hook that fires when it shouldn't, misses when it should, exits silently, hangs, or has a `set -e` script aborting unexplained

The `~/.claude/lazy/code/` folder has three files; load each only when its own trigger fires. Do NOT load the whole folder by default. `code.md` covers refactoring, naming, function shape, comments, and shell rules in one file; `design.md` and `debugging.md` are conditional and usually skipped.

- [`~/.claude/lazy/code/code.md`](.claude/lazy/code/code.md). **Read when** any of:
  - BEFORE the first `Write`/`Edit` of any source/code file (anything a formatter like `gofmt`/`prettier`/`black`/`shfmt`/`rustfmt` would touch; one-line changes and brand-new wrappers/scripts/CLIs count).
  - BEFORE adding, editing, or removing a comment (`//`, `#`, `/*`, `"""`, `'''`, docstring) in a code file.
  - User asks for new code: "write a script", "create a wrapper/utility/CLI/helper", "I want a command/tool".
  - User asks for a new feature or implementation: "new feature", "add a feature", "implement X", "add X to <project>", "build X for <project>", "support X in <project>", "can we add X".
  - User asks for a code change: "refactor/clean up/extract/rename/simplify <code object>", "update/modify/tweak/fix my <script/program/config>", "change X in <file>".
  - Skip: bare `rename`/`extract`/`simplify` with no code object (e.g. "rename a column") does NOT fire.

- [`~/.claude/lazy/code/design.md`](.claude/lazy/code/design.md). **Read when** any of:
  - planning code structure across more than one file: where logic should live, file/module layout, splitting an existing file, moving functions/types between files, adding a new package or module
  - touching code that already spans multiple files in coordinated ways (cross-file refactor, layer reshuffle)
  - `Read` returned a code file ≥300 LOC AND the next `Write`/`Edit` adds a new top-level responsibility (a new function/type/section unrelated to the existing ones in the file)
  - editing two or more files in the same turn where one calls into the other (client/service/repository layout), or the user said "split this file", "where should X live", "which layer owns Y", "add a new package for Z"

  **Skip ONLY if ALL hold:** (a) the whole program is in a single file, (b) the file is under 200 LOC including blanks, (c) there is exactly one top-level entry point and no internal layering (no client/service/repo split, no per-concern helpers grouped into sections). If any of (a)/(b)/(c) is uncertain, do NOT skip; load it. Typical skip targets: wrapper CLIs, one-shot utilities, glue scripts, ad-hoc shell tools.

- [`~/.claude/lazy/code/debugging.md`](.claude/lazy/code/debugging.md). **Read when** any of:
  - user says "debug" / "can't see what's happening" / "dump" / "print/inspect what X contains" / "why is X wrong" / "trace what happens when" / "I can't tell what this struct/value contains"
  - about to add a `log.`/`fmt.Print`/`println!`/`print(`/`console.log`/`eprintln!`/`puts`/`p `/`pp` call to source that isn't a test fixture, AND the call is ad-hoc debug-only (not first-class production logging or structured prod tracing)
  - adding a `String()` / `__repr__` / `Display` helper or a `Dump*` / `_string.go` file, OR creating a file literally named `debug.go` / `dump.go` / `_string.go`
  - about to invoke `dlv` / `gdb` / `pdb` / `lldb` from Bash
  - writing a reproducer or regression test for a bug the user has identified
  - user has sent 2+ consecutive turns about the same bug without resolution

  **Skip ONLY when:** no bug is being investigated AND no debug-only logging/tracing/dump code is being added AND no `String()`/`__repr__`/`Display` helper is being touched AND the user did not use a debug-intent phrase from the list above. If any fire-clause matches, the fire wins; do not skip. Concrete skip targets: fixing a typo, renaming a variable, adding a new endpoint, building a CLI wrapper.

- [`~/.claude/lazy/external-apis.md`](.claude/lazy/external-apis.md). **Read when** any of:
  - editing a file that constructs or describes an HTTP request to a third-party API: URL, method, headers, body, query params, or auth flow
  - editing code or config that calls a third-party API
  - swapping one third-party endpoint or operation for another (per-resource vs bulk, one verb vs another, one content-type vs another)
  - review feedback that says "the docs say X but our code does Y" for any third-party API

- [`~/.claude/lazy/plugins.md`](.claude/lazy/plugins.md). **Read when** any of:
  - authoring or editing any Claude Code plugin or marketplace manifest (`.claude-plugin/marketplace.json`, `plugin.json`, plugin `dependencies`, `allowCrossMarketplaceDependenciesOn`)
  - managing plugins: running `claude plugin …`, installing/enabling/updating a plugin, or diagnosing why a plugin edit didn't take effect (stale version-keyed cache), `/reload-plugins`
  - any question about how Claude Code plugins work (anatomy, `/plugin:skill` namespacing, cross-marketplace deps, source-vs-cache)
  - This is the general mechanism; `marketplaces.md` is my concrete `~/marketplaces/` instances.

- [`~/.claude/lazy/marketplaces.md`](.claude/lazy/marketplaces.md). **Read when** any of:
  - editing any file under `~/marketplaces/` or `~/.dotfiles/general/marketplaces/` (a Claude Code plugin/marketplace)
  - the user says "update the plugin", "update my auto-new-day skills", or names a skill in the generic `auto-new-day` plugin
  - running any `claude plugin …` command (install / marketplace add|update|remove / enable), or asked where a plugin/skill lives or how to edit/apply a plugin change
  - the user mentions `~/marketplaces`, "the marketplace", or the auto-new-day morning sweep / its systemd timer

- [`~/.claude/lazy/tmux.md`](.claude/lazy/tmux.md). **Read when** any of:
  - editing `tmux.conf` or any script under `.local/share/scripts/utilities/tmux/`
  - about to test a tmux config/script change (window naming, hooks, key bindings) before committing it
  - diagnosing a tmux window/pane naming, title, or automatic-rename issue

- [`~/.claude/lazy/hunk.md`](.claude/lazy/hunk.md). **Read when** any of:
  - the user says "open in hunk", "show it in hunk", "hunk the diff", or otherwise names hunk
  - running any `hunk` command (`hunk diff`, `hunk session ...`), or installing/upgrading `hunkdiff`
  - a `hunk session` command errors (no session, line not covered, runtime state unsafe)

- [`~/.claude/lazy/rclone-remotes.md`](.claude/lazy/rclone-remotes.md). **Read when** any of:
  - running any `rclone` command, or about to upload / download / sync / mount files to or from a Google Drive
  - the user asks to upload something to their Google Drive / Drive / gdrive / a gmail account
  - editing `~/.config/rclone/rclone.conf`, or the `rcmg` / other `rc*` rclone aliases in `~/.config/zsh/.aliases`
  - the user names a remote (`alejandrobernal.fx-google-drive`, `unal-google-drive`) or hits an rclone auth error (`invalid_grant`, token expired) needing a reconnect

- [`~/.claude/lazy/tray-icons.md`](.claude/lazy/tray-icons.md). **Read when** any of:
  - editing or restarting `prs-status-tray`, `notify-tray.py`, or `notification-tray`, or any other pystray / GTK StatusIcon script
  - the user mentions tray / taskbar / trayer icons, "the bubble", "the circle", or an icon's color or right-click menu
  - running `pkill` against a tray process

- [`~/.claude/lazy/dotfiles-encryption.md`](.claude/lazy/dotfiles-encryption.md). **Read when** any of:
  - running `git secret`, `dotpass`, `dotpassfile`, or `dotpassrm`, or about to commit / push a `*.scr` file
  - a plaintext secret under `~/.dotfiles/personal` changed (e.g. `.config/rclone/rclone.conf`, `.local/share/.pass/*`) and needs re-encrypting and pushing
  - the user says "encrypt the config and push", "update the secret in dotfiles", or mentions `.scr` / git-secret / `SECRETS_EXTENSION`
  - restoring secrets on a new machine (`git secret reveal`)

- [`~/.claude/lazy/android.md`](.claude/lazy/android.md). **Read when** any of:
  - running any `adb` command against a phone, or installing/testing an app on the phone
  - doing Android, Flutter, or other mobile app work that touches a real device
  - about to change phone settings (screen timeout, lock, permissions) over adb
  - an Okta Verify push needs approving, or pairing adb with the phone over Wi-Fi (pair code / port)

- [`~/.claude/lazy/phone.md`](.claude/lazy/phone.md). **Read when** any of:
  - the environment's OS Version / `uname -r` contains `android`, or `hostname` prints `localhost`, or `~/.machine_metadata` has `id=phone`
  - about to run `adb`, `pm`, `am`, `docker`, or install an APK
  - a command fails with `command not found` for a tool expected on a normal Linux box, or `GOROOT` errors
  - the user mentions "my phone", "termux", or "on the phone"

- [`~/.claude/lazy/mac-input.md`](.claude/lazy/mac-input.md). **Read when** any of:
  - about to run `cliclick`, or `osascript` with `System Events` `keystroke` / `key code` / `click`, to drive a macOS app or dialog
  - a synthetic key press (Enter/Return) seems ignored, or a macOS password dialog needs filling from a script
  - the user mentions Colemak or the keyboard layout while automating input

- [`~/.claude/lazy/playwright.md`](.claude/lazy/playwright.md). **Read when** any of:
  - the user says "pnogui", "playwright no gui", "headless playwright", "agent mode" for the browser, or complains the browser window takes focus
  - about to call any `mcp__plugin_playwright_playwright__*` browser tool, or write/run a Playwright script from Bash

- [`~/.claude/lazy/personal.md`](.claude/lazy/personal.md) (private, from the personal submodule; absent on machines without it). **Read when** any of:
  - the user mentions their house, apartment, storage apartment, rent, building fee ("administración"), landlord, real-estate agent, or a monthly bill
  - running `pay-bill`, `pay-approval`, `storage-apartment`, or any skill that pays something
  - a `pay-guard` hook block appears
  - the user asks which of their personal email accounts, bank account, or ntfy topic something goes to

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
