#!/usr/bin/env bash
# Usage: connect.sh <partner-id> <partner-password>
# Prints the X window id of the remote session window on success.
# Needs: X11, xdotool, wmctrl, passwordless `sudo -n`, TeamViewer in /opt/teamviewer,
# and TEAMVIEWER_ACCOUNT_EMAIL / TEAMVIEWER_ACCOUNT_PASSWORD (outgoing connections need a signed-in account).
set -euo pipefail

partner_id="${1:?partner id}"
partner_pw="${2:?partner password}"
tv_bin=/opt/teamviewer/tv_bin/script/teamviewer

wait_window() {
	local title="$1" tries="${2:-30}"
	for _ in $(seq "$tries"); do
		wmctrl -l | awk -v t="$title" 'index($0, t) { print $1; exit }' | grep . && return 0
		sleep 1
	done
	return 1
}

click_in() {
	local win="$1" x="$2" y="$3" wx wy
	eval "$(xdotool getwindowgeometry --shell "$win" | grep -E '^(X|Y)=')"
	wx=$X wy=$Y
	xdotool windowactivate --sync "$win" mousemove $((wx + x)) $((wy + y)) click 1
	sleep 0.3
}

main_window() { wmctrl -l | awk '$NF == "TeamViewer" && NF == 4 { print $1; exit }'; }

if [ -z "$(main_window)" ]; then
	setsid nohup sudo -n --preserve-env=DISPLAY,XAUTHORITY sh -c \
		"unset SUDO_UID SUDO_GID SUDO_USER SUDO_COMMAND; exec $tv_bin --allowRoot" >/dev/null 2>&1 </dev/null &
	for _ in $(seq 40); do [ -n "$(main_window)" ] && break; sleep 1; done
fi
win="$(main_window)"
[ -n "$win" ] || { echo "TeamViewer main window did not appear" >&2; exit 1; }

connect() {
	local width
	width=$(xdotool getwindowgeometry --shell "$win" | awk -F= '/^WIDTH/ { print $2 }')
	click_in "$win" $((width - 208)) 20
	xdotool key ctrl+a type --delay 40 "$partner_id"
	xdotool key Return
}

connect
sleep 3
if dialog=$(wait_window "Account required" 3); then
	wmctrl -ic "$dialog"
	click_in "$win" 95 100
	click_in "$win" 370 125
	xdotool key ctrl+a type --delay 30 "$TEAMVIEWER_ACCOUNT_EMAIL"
	click_in "$win" 370 179
	xdotool type --delay 30 "$TEAMVIEWER_ACCOUNT_PASSWORD"
	xdotool key Return
	sleep 10
	connect
fi

auth=$(wait_window "TeamViewer Authentication" 30) || { echo "no password prompt from partner" >&2; exit 1; }
click_in "$auth" 274 75
xdotool type --delay 40 "$partner_pw"
xdotool key Return

for _ in $(seq 40); do
	session=$(wmctrl -l | awk '/ — TeamViewer$/ && !/Authentication|Account required/ { print $1; exit }')
	[ -n "$session" ] && { echo "$session"; exit 0; }
	sleep 1
done
echo "session window did not open" >&2
exit 1
