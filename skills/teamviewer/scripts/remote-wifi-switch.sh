#!/usr/bin/env bash
# Usage: remote-wifi-switch.sh <session-window> <new-ssid> <new-key> <fallback-ssid> [fallback-minutes]
# Types one line into the remote laptop's focused cmd window: adds a WPA2 profile for <new-ssid>,
# starts a "tvsafety" timer that rejoins <fallback-ssid> if there is no internet, then connects. The session drops right after.
set -euo pipefail

win="$1" ssid="$2" key="$3" fallback="$4" minutes="${5:-2}"
profile="<?xml version=''1.0''?><WLANProfile xmlns=''http://www.microsoft.com/networking/WLAN/profile/v1''><name>$ssid</name><SSIDConfig><SSID><name>$ssid</name></SSID></SSIDConfig><connectionType>ESS</connectionType><connectionMode>manual</connectionMode><MSM><security><authEncryption><authentication>WPA2PSK</authentication><encryption>AES</encryption><useOneX>false</useOneX></authEncryption><sharedKey><keyType>passPhrase</keyType><protected>false</protected><keyMaterial>$key</keyMaterial></sharedKey></security></MSM></WLANProfile>"

line="cls & powershell -NoP -c \"\$x='$profile'; \$x | Set-Content -Encoding ASCII \$env:TEMP\\p.xml; netsh wlan add profile filename=\$env:TEMP\\p.xml user=current; Remove-Item \$env:TEMP\\p.xml\""
# Fallback checks real internet, not just Wi-Fi: after the wait it pings 8.8.8.8 every 15s for 5 min
# and rejoins <fallback-ssid> on each failure, so a joined-but-dead network still recovers.
line+=" & start \"tvsafety\" /min powershell -NoP -c \"\$host.ui.RawUI.WindowTitle='tvsafety'; Start-Sleep $((minutes * 60)); foreach(\$i in 1..20){ if(Test-Connection 8.8.8.8 -Count 1 -Quiet){break}; netsh wlan disconnect; netsh wlan connect name='$fallback'; Start-Sleep 15 }\""
line+=" & netsh wlan connect name=$ssid"

xdotool windowactivate --sync "$win"
xdotool type --delay 15 "$line"
xdotool key Return
echo "switch sent at $(date +%H:%M:%S); fallback to $fallback in $minutes min unless cancelled"
