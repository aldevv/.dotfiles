#!/usr/bin/env python3
"""Tray icon shown while call-transcribe is recording; exits when the recording stops.

Green "OK": mic + system audio. Orange "MIC": mic only (the other side is not captured).
Red "!": the recorder died, nothing is being saved. Blue "...": transcribing.
"""
import os
import re
import shlex
import shutil
import subprocess
import sys
import time
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

# pystray's Xorg backend still resizes icons with the Pillow 9 constant PIL.Image.ANTIALIAS.
if not hasattr(Image, "ANTIALIAS"):
    Image.ANTIALIAS = Image.LANCZOS

import pystray

STATE_DIR = Path.home() / ".cache" / "call-transcribe"
PIDS_FILE = STATE_DIR / "pids"
SOURCES_FILE = STATE_DIR / "sources"
CURRENT_FILE = STATE_DIR / "current"
TRANSCRIBING_FILE = STATE_DIR / "transcribing"
SCRIPT = Path(__file__).resolve().parent / "call-transcribe.sh"
STYLES = {
    "ok": ((40, 167, 69), "OK"),
    "mic_only": ((230, 126, 34), "MIC"),
    "dead": ((211, 47, 47), "!"),
    "transcribing": ((30, 136, 229), "..."),
}


def read(path):
    try:
        return path.read_text().strip()
    except OSError:
        return ""


def is_alive(pid):
    try:
        os.kill(int(pid), 0)
        return True
    except (OSError, ValueError):
        return False


def recorder_pids():
    return read(PIDS_FILE).split()


def transcribing_pid():
    return read(TRANSCRIBING_FILE).split(" ", 1)[0]


def is_recording():
    return PIDS_FILE.exists()


def is_transcribing():
    return is_alive(transcribing_pid())


def state():
    if not is_recording() and is_transcribing():
        return "transcribing"
    if not any(is_alive(pid) for pid in recorder_pids()):
        return "dead"
    if read(SOURCES_FILE).startswith("mic only"):
        return "mic_only"
    return "ok"


def elapsed():
    pids = recorder_pids()
    if not pids:
        return ""
    out = subprocess.run(["ps", "-o", "etime=", "-p", pids[0]], capture_output=True, text=True)
    return out.stdout.strip()


def font(size):
    for name in ("DejaVuSans-Bold.ttf", "/System/Library/Fonts/Helvetica.ttc"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def make_icon(kind):
    rgb, label = STYLES[kind]
    img = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw.ellipse((2, 2, 62, 62), fill=rgb)
    text_font = font(30 if len(label) <= 2 else 22)
    draw.text((32, 33), label, fill="white", font=text_font, anchor="mm")
    return img


def transcribe_progress():
    chunks = read(STATE_DIR / "progress")
    if chunks:
        return f" ({chunks} parts done)"
    found = re.findall(r"progress =\s*(\d+)%", read(STATE_DIR / "whisper.log"))
    return f" {found[-1]}%" if found else ""


def title(kind):
    lines = {
        "ok": "Recording: mic + system audio",
        "mic_only": "Recording MIC ONLY: the other side is not captured",
        "dead": "Recorder stopped unexpectedly: nothing is being saved",
        "transcribing": "Transcribing{progress}, a notification pops up when it's done",
    }
    if kind == "transcribing":
        return f"{lines[kind].format(progress=transcribe_progress())}\n{read(TRANSCRIBING_FILE).split(' ', 1)[-1]}"
    return f"{lines[kind]} ({elapsed()})\n{read(CURRENT_FILE)}"


def open_location(icon, item):
    path = read(CURRENT_FILE)
    if not Path(path).exists():
        path = str(Path(path).parent)
    if sys.platform == "darwin":
        cmd = ["open", "-R", path]
    elif shutil.which("nautilus"):
        cmd = ["nautilus", "--select", path]
    else:
        cmd = ["xdg-open", str(Path(path).parent)]
    subprocess.Popen(cmd, start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def stop_recording(icon, item):
    notify = "osascript -e 'display notification \"$t\" with title \"Call transcribed\"'" \
        if sys.platform == "darwin" else 'notify-send "Call transcribed" "$t"'
    opener = "open" if sys.platform == "darwin" else "xdg-open"
    script = (f't=$({shlex.quote(str(SCRIPT))} stop 2>&1 | tail -1); {notify}; '
              f'case "$t" in *.txt) {opener} "$t" ;; esac')
    subprocess.Popen(["sh", "-c", script], start_new_session=True,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def open_menu_on_left_click(icon):
    status_icon = getattr(icon, "_status_icon", None)
    if status_icon is not None:
        status_icon.connect("activate", lambda si: icon._on_status_icon_popup_menu(si, 0, 0))


def poll(icon):
    icon.visible = True
    shown = None
    idle_polls = 0
    while idle_polls < 2:
        idle_polls = 0 if is_recording() or is_transcribing() else idle_polls + 1
        kind = state()
        if kind != shown:
            icon.icon = make_icon(kind)
            icon.update_menu()
            shown = kind
        icon.title = title(kind)
        time.sleep(2)
    os._exit(0)


def main():
    icon = pystray.Icon(
        "call-transcribe",
        make_icon(state()),
        title(state()),
        menu=pystray.Menu(
            pystray.MenuItem("call-transcribe rec-tray", None, enabled=False),
            pystray.MenuItem(f"Open {read(CURRENT_FILE).replace(str(Path.home()), '~', 1)}", open_location),
            pystray.MenuItem("Stop", stop_recording, enabled=lambda item: is_recording()),
        ),
    )
    open_menu_on_left_click(icon)
    icon.run(setup=poll)


if __name__ == "__main__":
    main()
