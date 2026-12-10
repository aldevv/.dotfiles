#!/usr/bin/env bash
# Usage: shot.sh <window-id> <out.png>
# Screenshots one window and prints its screen position, so a pixel (x,y) in the PNG is clicked at (X+x, Y+y).
set -euo pipefail
import -window "$1" "$2"
xdotool getwindowgeometry --shell "$1" | grep -E '^(X|Y|WIDTH|HEIGHT)='
