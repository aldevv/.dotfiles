#!/usr/bin/env bash
# Stand-in for the claude TUI lines prs-status reads. $1=mode (idle|busy|dialog), $2=file that logs each submitted line.
mode=${1:-idle} log=${2:-/dev/null}
idle_screen() { printf '\033[2J\033[H─────\n❯\302\240\033[2mTry "edit <file>"\033[0m'; }
case "$mode" in
  dialog)
    printf ' ❯ No, exit\n   Yes, I trust this folder\n enter to confirm · esc to cancel\n'
    sleep 600
    ;;
  busy)
    printf '✻ Working… (3s · ↓ 10 tokens)\n─────\n❯\302\240\n  esc to interrupt\n'
    sleep 600
    ;;
esac
idle_screen
while IFS= read -r line; do
  echo "$line" >>"$log"
  printf '\n✻ Working… (2s · esc to interrupt)\n'
  sleep 4
  idle_screen
done
