---
name: teamviewer
description: Connect from this Linux laptop to any remote computer over TeamViewer and drive it (screenshots, clicks, typing, typed cmd lines) with xdotool. Use when the user says "teamviewer", gives a TeamViewer ID and password, or a task needs a browser or app on a remote machine. Not stowed by default: callers read this file and its scripts from `~/.dotfiles/skills/teamviewer/`. Preconditions: X11 session, xdotool, wmctrl, ImageMagick import, passwordless sudo -n, TeamViewer in /opt/teamviewer, and TEAMVIEWER_ACCOUNT_EMAIL / _PASSWORD in env.
argument-hint: "<partner-id> (password via env var)"
---

# TeamViewer remote control

`s=~/.dotfiles/skills/teamviewer/scripts`. Partner ID and password come from env vars.

## Connect

```bash
session=$($s/connect.sh "$PARTNER_ID" "$PARTNER_PASSWORD")
```

`connect.sh` starts TeamViewer if needed, signs into the TeamViewer account when the "Account required" dialog appears, enters the partner ID, types the partner password and prints the session window id. Its clicks are offsets inside each TeamViewer window, measured on TeamViewer 15 for Linux (main window 928x1021).

- "no password prompt from partner": the partner is offline or still coming up. Retry every 20s, no fixed sleeps.
- "session window did not open" while a late "TeamViewer Authentication" window is open: click its Password field, type the partner password, Return.

## Drive the remote screen

1. `$s/shot.sh "$session" <scratchpad>/s.png` prints `X`, `Y`; Read the PNG.
2. A point (x, y) in the PNG is clicked with `xdotool windowactivate --sync $session mousemove $((X+x)) $((Y+y)) click 1`. Scroll down with `click --repeat 6 5` (4 is up).
3. Type with `xdotool type --delay 40 "..."`; keys with `xdotool key Return`, `ctrl+l`, `ctrl+t`.
4. Run a cmd line: open a cmd window (taskbar), click into it, then `$s/remote-run.sh "$session" "<line>" [wait] [out.png]`.
5. Keep each Bash call short (no long sleeps): the user reads a long call as a freeze.

## Gotchas

- Never run plain `teamviewer` or `~/.local/bin/teamviewer`: the wrapper calls `sudo` and blocks on a password prompt. TeamViewer also refuses to start under sudo unless `SUDO_UID SUDO_GID SUDO_USER SUDO_COMMAND` are unset, which `connect.sh` does.
- Outgoing connections need a signed-in TeamViewer account (free account is fine). The account login is in Bitwarden as "TeamViewer " (trailing space in the name: match with `.strip()`).
- Prefer a fixed personal password on the partner (Opciones > Avanzado > Contraseña personal) plus "start with Windows": the random on-screen password changes on every restart.
- Dialogs sometimes ignore clicks on their buttons: close them with `wmctrl -ic <id>`.
- A click on "Sign In" can miss when a yellow banner shifts the layout: press Return in the password field instead.
- Pass passwords through env vars or `xdotool type --file <0600 file>`, never inline in the command.
- Windows PIN lock screen: type the PIN one digit at a time (`xdotool key <d>`, 0.6s apart): `type` drops digits. It unlocks on the last digit with no Enter, so anything typed after lands in whatever app has focus.
- Windows' Wi-Fi flyout keeps keyboard focus: Escape doesn't always close it. Click the target window first, then check a screenshot that the text arrived. Don't click "Conectar" there: it can leave the old network while waiting for a key.
- Firefox pops a translate panel on English pages for a Spanish Windows: "Cancelar" closes it.
- Elevated commands: `powershell -NoP -c "Start-Process cmd -Verb RunAs -ArgumentList '/k <cmd>'"`, then click "Sí" on the UAC prompt; TeamViewer sees and clicks UAC fine.
- The window manager tiles windows and ignores `windowsize` / maximize. Use TeamViewer's full-screen toolbar button (session window offset ~(777,20)); in full screen the toolbar's exit icon is at ~(1250,20) (both measured on a 1920x1080 remote) after nudging the mouse to the top edge.
- Before stopping, leave full screen or close the session window (`wmctrl -ic $session`): the user can't use the remote machine while a full-screen session covers it.

## Changing the remote's Wi-Fi (drops the session)

From a focused cmd window:

```bash
$s/remote-wifi-switch.sh "$session" "$NEW_SSID" "$NEW_KEY" <fallback-ssid> 2
```

It adds a WPA2 profile (manual connect), starts a `tvsafety` window that keeps rejoining the fallback SSID after N minutes (last arg, default 2) until 8.8.8.8 answers (gives up after about 5 min), and connects, all in one typed line. Retry `connect.sh` every 20s right after. `reconnecting=0` in `/opt/teamviewer/logfiles/TeamViewer15_Logfile.log` alone is NOT success: `Hide reconnect message, reconnect failed` means the session ended.

After a good reconnect, cancel the fallback: `$s/remote-run.sh "$session" 'taskkill /fi "WINDOWTITLE eq tvsafety*" /t /f'` (kill the window, not `timeout.exe`, or the fallback connect runs).

A timed drop works the same way: `start "tvsafety" cmd /c "netsh wlan disconnect & timeout /t 300 & netsh wlan connect name=<ssid>"`.

## Transferring a file to the remote

Do NOT push a long file with `xdotool type` (or chunked `echo ... >> file`). Over a
laggy link `type` drops characters and the input queue backs up for minutes, so
later commands stall behind the half-typed ones. If it stalls, disconnect and
reconnect (`wmctrl -ic $session`, close the "Sponsored session" dialog that
follows, then `connect.sh` again): that flushes the stuck queue.

For anything past a few hundred characters, upload on your machine and `curl` it
down on the remote in one short command (Windows 10+ ships `curl.exe`):

```bash
raw=$(gh api gists/$(basename $(gh gist create --desc tmp file.py | grep -oE 'https://\S+')) --jq '.files["file.py"].raw_url')
curl -s "$raw" -o /tmp/rt && cmp -s file.py /tmp/rt && echo ok   # verify roundtrip first
```

Then on the remote: `curl -s -o %USERPROFILE%\dir\file.py "<raw>"`. A secret gist's
raw URL needs no auth to fetch; delete the gist after (`gh gist delete <id>`).
tmpfiles.org works without an account but its `/dl/` link serves an interstitial;
0x0.st, clbin, envs.sh and paste.rs were dead or parked (Dec 2026), so prefer gist.
Keep nothing private in the paste.

## Other

- Run `bw` writes (`sync`, `edit`, `create`) with `run_in_background`: on a slow link they take minutes and the foreground call looks frozen.
