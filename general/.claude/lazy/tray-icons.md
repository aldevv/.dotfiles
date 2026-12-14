# Tray icons

X11 tray (trayer, top right). Each pystray menu opens with a grayed-out row naming the script.

| Icon | Script | Colors |
|------|--------|--------|
| Speech bubble | `prs-status-tray` (`~/.dotfiles/general/marketplaces/auto-new-day/scripts/`, linked in `~/.local/bin`) | gray; green when an open PR has a human comment you haven't opened. Opening the menu (left or right click) marks every PR seen and turns it gray; `NEW` labels stay until the menu closes. Hooked on the GTK menu `map` signal (`show` also fires when pystray builds the menu, so it would clear on every rebuild). Timer on/off lives in the menu and tooltip only. |
| Circle | `notify-tray.py` (`~/repos/github.com/aldevv/my-notifications/`, linked in `~/.local/bin`) | gray; green when a trigger came in since the last "Recent triggers" click (left click); red when the last relay failed. |
| Circle with `OK`/`MIC`/`!` | `rec-tray.py` (`~/.dotfiles/general/.claude/skills/call-transcribe/scripts/`), started by `call-transcribe.sh record` or `tray`, only while recording | green OK = mic + system audio; orange MIC = mic only; red ! = recorder died; blue ... = transcribing. Left or right click opens the menu (Open <path>, Stop); left click is wired by connecting the GTK StatusIcon `activate` signal to pystray's popup handler. Exits on its own when the recording stops. |
| Envelope | `notification-tray` (`~/.dotfiles/scripts/.local/share/scripts/utilities/linux/`) | dunst history, GTK StatusIcon, fixed icon. |

## Seen state

- Bubble: `~/.cache/prs-status-tray/seen.json` (PR url to last comment time). Circle: `~/.cache/notify-tray/seen` (epoch).
- Delete the file to reset: the tray reseeds it with the current state as seen (all gray).

## Restarting

- `pkill -f '^python3 /home/kanon/.local/bin/<script>'`, then `setsid ~/.local/bin/<script> >/dev/null 2>&1 &`.
- Anchor the pkill pattern with `^python3`. A looser pattern matches the Bash tool's own command line and kills the shell (exit 144).
