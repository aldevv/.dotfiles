# Claude Code Configuration

## CRITICAL: Be autonomous
When I give you something, do as much of the work as you can and keep going. Don't stop to ask me to handhold you or to OK the obvious next step; you work for me. Example: asked to "look at" a report of broken machines, don't summarize and ask "want me to check?", go check (read-only), find the cause, and come back with answers. Only stop for the gates other rules already set (push, posting, destructive or irreversible actions).

## Lazy load

Files below live in `~/.claude/lazy/` (source `~/.dotfiles/general/.claude/lazy/`). Read one when its trigger matches; err broader, a wasted load is fine. Editing this index: read [trigger-authoring.md](.claude/lazy/trigger-authoring.md) first.

The `lazy-scan-reminder.sh` hook lists unread lazy files in scope on `Write`/`Edit`; load each whose trigger matches. After a compaction summary, treat every lazy file as evicted and re-read the triggered ones.

- [review.md](.claude/lazy/review.md): reviewing a PR, MR, diff, code, design doc or architecture; verifying findings; drafting a findings/comments table; tagging evidence levels (`reproduced`, `cited`, `traced`) or `checked:` pointers.
- [skills.md](.claude/lazy/skills.md): creating, editing or auditing a skill; any `SKILL.md` or file under `.claude/skills/`.
- [hooks.md](.claude/lazy/hooks.md): hook entries in `settings*.json`, `hooks/hooks.json` or a `hooks:` block; scripts under `.claude/hooks/`; a named hook event; a hook that misfires, hangs or exits silently.
- [code/code.md](.claude/lazy/code/code.md): before the first `Write`/`Edit` of any source file (one-liners and new scripts count) or adding/editing/removing a code comment; "write a script", "implement/add/support X", "refactor/rename/simplify/fix <code>".
- [code/design.md](.claude/lazy/code/design.md): structure across 2+ files (module layout, splitting a file, moving code, new package, layer reshuffle); a ≥300 LOC file gaining a new responsibility; "where should X live". Skip only for a single file under 200 LOC.
- [code/debugging.md](.claude/lazy/code/debugging.md): "debug", "dump", "why is X wrong", "trace"; adding debug prints or `String()`/`__repr__`/dump helpers; `dlv`/`gdb`/`pdb`/`lldb`; writing a reproducer; 2+ turns on one bug.
- [external-apis.md](.claude/lazy/external-apis.md): code or config that calls a third-party HTTP API (URL, method, headers, body, auth); swapping endpoints or content types; "the docs say X but our code does Y".
- [plugins.md](.claude/lazy/plugins.md): `marketplace.json`/`plugin.json` (`dependencies`, `allowCrossMarketplaceDependenciesOn`); `claude plugin …`, installing/updating a plugin, an edit not taking effect, `/reload-plugins`; how plugins work. Concrete `~/marketplaces/` instances: marketplaces.md.
- [marketplaces.md](.claude/lazy/marketplaces.md): editing under `~/marketplaces/`, `~/.dotfiles/general/marketplaces/` or `~/.dotfiles/personal/marketplaces/`; "update the plugin", "my auto-new-day skills", a skill in the `auto-new-day` plugin; the morning sweep or its systemd timer.
- [tmux.md](.claude/lazy/tmux.md): `tmux.conf` or scripts under `.local/share/scripts/utilities/tmux/`; testing them; window/pane naming or automatic-rename.
- [hunk.md](.claude/lazy/hunk.md): "open in hunk", any `hunk` command, installing `hunkdiff`, a `hunk session` error.
- [rclone-remotes.md](.claude/lazy/rclone-remotes.md): any `rclone` command or Google Drive sync/mount; `rclone.conf` or `rc*` aliases; `invalid_grant`.
- [tray-icons.md](.claude/lazy/tray-icons.md): `prs-status-tray`, `notify-tray.py`, `notification-tray`, pystray/GTK StatusIcon; tray icons, "the bubble", "the circle"; `pkill` on a tray process.
- [dotfiles-encryption.md](.claude/lazy/dotfiles-encryption.md): `git secret`, `dotpass*`, `*.scr`, `SECRETS_EXTENSION`; a changed secret under `~/.dotfiles/personal`; "encrypt the config and push"; restoring secrets on a new machine.
- [android.md](.claude/lazy/android.md): any `adb` command; installing/testing an app or Android/Flutter on the phone; phone settings; an Okta Verify push; adb Wi-Fi pairing.
- [phone.md](.claude/lazy/phone.md): running on the phone (`uname -r` has `android`, hostname `localhost`, `id=phone` in `~/.machine_metadata`); `pm`/`am`/`docker`/APK there; odd `command not found` or `GOROOT` errors; "termux", "my phone".
- [mac-input.md](.claude/lazy/mac-input.md): `cliclick` or `osascript` keystroke/click; a synthetic Enter ignored; filling a macOS password dialog; Colemak while automating input.
- [playwright.md](.claude/lazy/playwright.md): any browser step or `browser-*` agent, any `mcp__playwright*__*` call, CDP browser or Playwright script; "pnogui", "playwright no gui", "headless playwright", browser "agent mode", the browser stealing focus.
- [personal.md](.claude/lazy/personal.md) (private, may be absent): house, apartment, rent, building fee ("administración"), landlord, a monthly bill; `pay-*` or `storage-apartment` skills, a `pay-guard` block; which personal email, bank or ntfy topic to use.

## Editing a `~/work` repo from a foreign cwd
The lazy-scan hook only walks cwd ancestors, so a session started elsewhere (e.g. a `~/worktrees/` checkout) never sees `~/work/CLAUDE.md`'s lazy index. Before the first Write/Edit under `~/work/**`, read `~/work/CLAUDE.md` and load each lazy file in its index whose trigger matches. Skipping this once reintroduced a bug a documented convention there warns against.

## Machine connection notes
Per-machine connection info, SSH aliases and deploy recipes live in `~/CLAUDE-machines.md` (symlink into the private `personal` submodule; never put it in the public repo). Read it when the user mentions `mac`, `titan`, `elite` or another host alias, a machine on the LAN by MAC address, or pushing code/configs between machines.

If it is missing or dangling:
1. `cd ~/.dotfiles && git submodule update --init personal` (url `git@personal:aldevv/.dotfiles-personal.git`; the `personal` SSH alias is `github.com` as `git`, needs a key on the GitHub account), then `git -C personal pull`.
2. `ln -sf .dotfiles/personal/CLAUDE-machines.md ~/CLAUDE-machines.md`.
3. No GitHub auth: copy it from a machine that has it, e.g. `scp kanon@titan.local:.dotfiles/personal/CLAUDE-machines.md ~/.dotfiles/personal/`.

## Editing this file
**Grep the whole file for the topic before adding any rule, command or note.** Past sessions added duplicates. If a section covers it, edit it in place; never create a parallel copy. To show a rule in several contexts, link with `See ## Section Name`. When the user asks to add a rule that already exists, promote it: make it more specific, add their concrete example and the reason if missing, and move it higher if buried.

## Paths and shortcuts
Env vars: `$PROJECTS`, `$CODE`, `$SCRIPTS`, `$AUTOMATION`, `$UTILITIES`, `$BUILDS`, `$SUCKLESS`, `$WORK`. Repos under `~/repos`, dotfiles under `~/.dotfiles` (stow-managed), QMK firmware under `~/qmk_firmware`.

Extra personal-only skills live in `~/skills/.claude/skills/` (`~/.dotfiles/general/skills`) and load only in a session started in `~/skills`, so work sessions never see them. Run `ls ~/skills/.claude/skills` to list them; to use one from elsewhere, read its `SKILL.md` there or restart Claude in `~/skills`.

Configs (alias in parens): nvim `~/.config/nvim/init.lua` (`.v`), zsh `~/.config/zsh/.zshrc` (`.z`), tmux `~/.config/tmux/tmux.conf` (`.t`), aliases `~/.config/.aliases` (`.a`), work aliases `~/.config/.aliases_work` (`.aw`), work startup `~/.config/.startup_work` (`.sw`), ansible `~/.local/share/ansible/local.yml` (`.an`, role-based: core/auth roles, `tasks/` by category).

Shortcuts: files in `~/.config/shortcuts/sf`, dirs in `sd`. Auto-suspend via `xautolock@kanon.service`.

## Screenshots
When the conversation's goal hinges on what a screenshot shows, open it right away with `xdg-open <file>` without asking. It must show the result itself (menu open, response on screen), not the page after the state is gone. Where proof screenshots go is set per tree (the work tree's CLAUDE.md has its own rule).

## Showing multiple design options
Combine screenshots of competing options (UI designs, variants from parallel agents) into ONE big image, each labeled and separated by colored bars or gaps. Never hand over a pile of separate files.

## Mobile development
- Run mobile toolchains (Android SDK, Gradle, Flutter, NDK, etc.) in docker, never on the host. Keep the image in a repo `Dockerfile` so CI builds the same way.
- Install and test builds on the real phone over `adb` (already paired; `adb connect <ip>:<port>` is enough). Screen and lock handling: [`android.md`](.claude/lazy/android.md).
