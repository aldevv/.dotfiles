---
name: call-transcribe
description: Record a call or meeting (any meeting app) and transcribe it locally with whisper.cpp, on macOS or Linux. Triggers on "/call-transcribe", "transcribe the call", "transcribe the meeting", "record this call", "start recording the meeting", "stop recording and transcribe", "transcribe my meeting recording", "summarize the call I just had". Audio never leaves the machine. Not for video editing (video-edit).
argument-hint: "[record | stop | status | check | deps | latest | <path to audio/video file>]  (no arg: start recording, or stop and transcribe if already recording)"
---

# call-transcribe

Helper: `~/.claude/skills/call-transcribe/scripts/call-transcribe.sh` (call it `$S` below). Transcripts land in `~/Documents/call-transcripts/` as `.txt` and `.srt`.

## Consent first

Recording people who don't know about it is illegal in many places. Prefer the meeting app's own Record button: it notifies everyone. When starting a recording, tell the user once that others in the call must know they're being recorded, but don't wait for an answer: start it.

## Pick the mode from the request

| Request | Run |
|---|---|
| bare `/call-transcribe`, "transcribe the call", "record this call" | `$S` (toggle: idle starts recording, recording stops and transcribes) |
| "transcribe the latest recording", "transcribe my meeting app's recording" | `$S transcribe` (newest audio/video file in the search folders, see Config) |
| a file path | `$S transcribe <file>` |
| "start recording" | `$S record` |
| "stop recording", "the call ended" | `$S stop` (stops and transcribes) |
| "am I recording?" | `$S status` (file, sources, elapsed time) |
| "is it set up?", "test my audio", before a planned call | `$S check` |
| "where's the recording icon?", icon missing | `$S tray` (shows it again) |

## Starting a recording

1. Run `$S` / `$S record` in the foreground. It only needs ffmpeg and returns in ~3s; it never waits on the transcriber. If whisper or the model is missing it starts `$S deps` in the background itself (log: `~/.cache/call-transcribe/deps.log`), so it's ready by the time the call ends.
2. `record` puts an icon in the system tray that stays while recording: green `OK` = mic + system audio, orange `MIC` = mic only, red `!` = the recorder died (nothing is being saved), blue `...` = transcribing. Clicking it (left or right) opens a menu: "Open <file path>" (shows the recording in the file manager) and "Stop" (stops, transcribes, sends a desktop notification and opens the `.txt`). It turns blue while transcribing and goes away when that finishes. `$S transcribe` shows the blue icon too. Needs a python with `pystray` + Pillow (the shared `~/.local/share/trays-venv` first, then `python3`); on Linux it uses `PYSTRAY_BACKEND=gtk` unless that's already set. Without them `record` prints a note and records anyway. Mention the icon to the user.
3. Read its `sources:` line and report it. `mic + system audio (...)` is the goal. `mic only` means the other side of the call is NOT being captured: fix it right away (see Troubleshooting) and restart, don't leave it running.
4. Never wrap `record` or `deps` in `timeout`: killing `deps` mid-download wastes the run (the download resumes next time, but the call isn't waiting for it).

`$S deps` installs the transcriber: on macOS `brew install whisper-cpp ffmpeg`; on Linux ffmpeg must come from the package manager, and whisper.cpp is built into `~/.local/bin`. The model (`small.en`, ~470 MB) goes to `~/.cache/whisper/`. Run it ahead of time on a new machine, in the background.

On Linux the recorder saves 16 kHz WAV chunks (`<name>.chunkNNN.wav`, 5 min each) and a background worker transcribes each finished chunk during the call at the lowest priority on 2 threads, so the meeting app keeps the CPU. On stop only the last chunk is left: the transcript is ready in about a minute however long the call was, and the chunks are merged into `<name>.m4a`, `.txt` and `.srt` (SRT times shifted per chunk) and deleted. macOS still records whole and transcribes on stop, which takes a few minutes for a 1h call. Either way, run `$S stop` with `run_in_background` and tell the user it's going. Only one transcription runs at a time: a second `transcribe` exits with `already transcribing <file> (pid N)`. When that happens, wait for the running one instead of starting whisper by hand (two whispers on one file halve the speed and fight over the same `.16k.wav`).

## Troubleshooting

- `mic only` on Linux: no default sink was found. The script tries `pactl`, then `wpctl` (PipeWire). Run `$S check` to see what it finds and the peak level of each source.
- Wrong microphone: `$S check` lists the mic sources; set `CALL_TRANSCRIBE_MIC=<source name>` (env var, e.g. in `~/.config/.aliases`) and restart the recording. A peak around -90 dB means that source is silent.
- On Linux the live `.m4a` stays at a few bytes until `stop`: ffmpeg writes the mixed audio when it finalizes. That's normal; judge health with `$S status` (recorder alive, elapsed growing), not file size.
- No tray icon: `cat ~/.cache/call-transcribe/tray.log`. A `Namespace AppIndicator3 not available` error means the backend wasn't set to `gtk`.
- Restarting mid-call: SIGINT the pids in `~/.cache/call-transcribe/pids`, wait for them to exit, rename the finished `.m4a` (e.g. `-part1`), then `$S record`. On stop, transcribe the renamed part too with `$S transcribe <file>`.

## Recording notes

- Recording captures the mic plus everything the machine plays (works with headphones or speakers), mixed into one `.m4a`.
- macOS: system audio comes from `scripts/systap.swift` (ScreenCaptureKit), compiled on first use into `~/.cache/call-transcribe/systap`. Needs Xcode command line tools and Screen Recording permission for the terminal app (System Settings > Privacy & Security). If `$S record` warns about the system recorder, only the mic was captured: tell the user which permission is missing.
- Linux uses the PulseAudio/PipeWire default sink's `.monitor` source.
- Meeting apps write their local recording only after the meeting ends, and conversion can take a minute; wait for the `.m4a`/`.mp4` to appear before transcribing.

## Config (env vars, all optional)

- `CALL_TRANSCRIBE_MIC`: mic source. Default `default` (the system default input). Linux: a pulse source name from `$S check`; macOS: an avfoundation audio device index or name.
- `CALL_TRANSCRIBE_SEARCH`: colon-separated folders searched for the newest recording. Default `~/Documents/Zoom:~/Documents/call-transcripts`. Add your meeting app's local recording folder here (e.g. in `~/.config/.aliases`).
- `CALL_TRANSCRIBE_DIR`: where recordings and transcripts go. Default `~/Documents/call-transcripts`.
- `CALL_TRANSCRIBE_BEAM`: beam size. Default `1` (greedy). A benchmark on real call audio (i7-1165G7): greedy on 4 physical cores was 1.75x faster than whisper's default beam 5 for ~95% the same words; 8 threads was slower than 4 (hyperthreads), and the q5_1 model and VAD were both less accurate without being faster. Set `5` for max accuracy.
- `CALL_TRANSCRIBE_CHUNK_SECS`: chunk length while recording on Linux. Default `300`. Each cut can drop a word or two at the boundary, so don't go much shorter.
- `CALL_TRANSCRIBE_MODEL`: whisper.cpp model name. Default `small.en`; `small` or `medium` for other languages.

## After transcribing

Print the transcript path. If "Stop" was clicked in the tray, the transcript is written in the background: look for the newest `.txt` in the output folder. If the user asked for a summary, read the `.txt` and give: a short summary, decisions, and action items with owners.
