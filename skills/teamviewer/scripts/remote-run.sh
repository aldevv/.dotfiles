#!/usr/bin/env bash
# Usage: remote-run.sh <session-window> "<cmd line>" [wait-seconds] [out.png]
# Types a line into the remote's focused cmd window, waits, screenshots the session.
set -euo pipefail
xdotool windowactivate --sync "$1"
xdotool type --delay 15 "$2"
xdotool key Return
sleep "${3:-5}"
[ -n "${4:-}" ] && import -window "$1" "$4"
true
