# systemd automation for `/auto-new-day`

User-level systemd units that run the sweep on weekday mornings. The HH:MM lives in `auto-new-day-sweep.timer`; inspect it with `launch-auto-new-day.sh --show-time` or change it with `--set-time HH:MM`. `launch-auto-new-day.sh --install` renders these templates into `~/.config/systemd/user/` and enables the timers.

## Goal

The sweep fires on the morning tick. When you sit down, the `AUTO-new-day` tmux session has one `sweep` window: the headless run's progress and report, followed by an interactive claude resumed on the same conversation, so you can ask follow-ups. The window stays open whether the sweep passed or failed. The sweep creates the other `AUTO-*` sessions lazily, one per bucket with work.

## Files

- `auto-new-day-sweep.service`: `Type=oneshot`. Runs the launcher, which waits for the sweep and exits with its result, so the unit fails when the sweep fails. `OnFailure=` starts the notify unit. `KillMode=process` keeps the tmux server and terminal alive when the unit ends.
- `auto-new-day-notify-failure.service`: sends one desktop notification (the same path that relays to the phone). Skips it when the sweep already sent a detailed one in the last 30 minutes.
- `auto-new-day-sweep.timer`: `Mon..Fri *-*-* HH:MM:00 <tz>`, `Persistent=true` so a missed run fires at the next boot or login.
- `prs-status.service` / `.timer`: routes new activity on your open PRs every 15 minutes.

Template placeholders `--install` fills: `__LAUNCHER__` (`AUTO_NEW_DAY_LAUNCHER`, default the engine launcher), `__SCRIPTS_DIR__`, `__WORKING_ROOT__`, `__STATE_DIR__`, `__TZ__`, `__SLASH__` (`AUTO_NEW_DAY_SLASH`, the slash command the sweep runs; the unit is its only source), `__PROFILE__` (`AUTO_NEW_DAY_PROFILE`), `__PRE_SWEEP_DIR__` (`AUTO_NEW_DAY_PRE_SWEEP_DIR` or the profile's `pre_sweep_dir`). Env wins over the profile.

## What runs

1. The launcher rotates `~/.cache/auto-new-day-sweep/sweep.log`, takes `<state_dir>/.sweep.lock` (refuses and exits 1 if a sweep holds it), replaces yesterday's `AUTO-new-day` session (renamed aside when it has non-sweep windows), and starts the `sweep` pane running `scripts/run-sweep.sh`. The pane output is piped to `sweep.log`.
2. With a display, it attaches `$TERMINAL`. Without one, the sweep still runs and the log says `tmux attach -t AUTO-new-day`.
3. `run-sweep.sh` holds the lock for the whole headless run, then:
   - `preflight.sh`: claude, jq, gh, git, tmux, flock present; gh authenticated; profile readable; warns on PreToolUse hooks without a `timeout`. A FAIL stops the run.
   - `prune-state.sh` when present.
   - every executable in the pre-sweep dir, in name order. Output goes to `<state_dir>/dates/<DATE>/sweep-run.log`; a line starting `WARN: ` lands in the report's `warnings:` block; a non-zero exit is a warning, not a stop.
   - `claude -p "<slash>" --output-format stream-json --verbose --max-turns <cap> --max-budget-usd <cap> --dangerously-skip-permissions`, raw JSONL to `<state_dir>/dates/<DATE>/sweep.jsonl`, readable progress in the pane. A watchdog kills it on total timeout or when the JSONL stops growing.
   - failure (non-zero exit, no result, an error result, a watchdog kill, or no `dates/<DATE>-report.md` on a normal run): appends `warnings:` with the reason, last tool call and resume command to the report (creating it if needed) and notifies.
   - releases the lock, then runs `claude --resume <session id>` in the pane, and a login shell after that.

Caps come from the profile `caps` block, env overrides them: `sweep_max_turns` (default 600, `AUTO_NEW_DAY_SWEEP_MAX_TURNS`), `sweep_max_budget_usd` (200, `AUTO_NEW_DAY_SWEEP_MAX_BUDGET_USD`), `sweep_timeout_min` (180, `AUTO_NEW_DAY_SWEEP_TIMEOUT_MIN`), `sweep_idle_min` (20, `AUTO_NEW_DAY_SWEEP_IDLE_MIN`). `AUTO_NEW_DAY_NOTIFY_CMD` replaces `notify-send` (called as `<cmd> <title> <body>`).

## Operate

- **Next fire:** `systemctl --user list-timers auto-new-day-sweep.timer`
- **Run now:** `systemctl --user start --no-block auto-new-day-sweep.service` (the unit stays active until the sweep ends)
- **Pause / resume:** `systemctl --user disable --now auto-new-day-sweep.timer` / `enable --now`
- **Launcher diagnostics:** `journalctl --user -u auto-new-day-sweep -f`
- **Sweep output:** `tail -F ~/.cache/auto-new-day-sweep/sweep.log`, raw events in `<state_dir>/dates/<DATE>/sweep.jsonl`
- **Tests:** `tests/run-sweep_test.sh` (fake claude, throwaway tmux server, scratch state)

## Dry run

`<engine_dir>/scripts/launch-auto-new-day.sh --dry-run` (or `AUTO_NEW_DAY_DRY_RUN=1`) uses the `AUTO-new-day-dryrun` session and `sweep-dryrun.log`. Discovery still runs against live data and writes `<state_dir>/dates/<DATE>-dryrun-create.md`; no dispatch session, no child claude, no state writes. The unit never passes the flag.

## Requirements

- systemd 245 or newer (inline timezone in `OnCalendar`).
- `claude`, `gh`, `jq`, `tmux`, `flock` on the unit's `Environment=PATH=`.
- `gh` authenticated as the account that owns the PRs, and the ticket source's MCP authenticated in the local Claude config.
- For the terminal and notifications: `DISPLAY` / `WAYLAND_DISPLAY` / `DBUS_SESSION_BUS_ADDRESS` in the user manager's environment (`systemctl --user show-environment`). Without a display the sweep still runs; attach by hand.
