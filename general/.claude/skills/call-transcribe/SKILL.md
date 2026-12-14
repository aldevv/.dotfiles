---
name: call-transcribe
description: Record a call or meeting (any meeting app) and transcribe it locally with whisper.cpp, on macOS or Linux. Triggers on "/call-transcribe", "transcribe the call", "transcribe the meeting", "record this call", "start recording the meeting", "stop recording and transcribe", "transcribe my meeting recording", "summarize the call I just had". Audio never leaves the machine. Not for video editing (video-edit).
argument-hint: "[record | stop | status | latest | <path to audio/video file>]  (no arg: start recording, or stop and transcribe if already recording)"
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
| "am I recording?" | `$S status` |

The first run installs deps (`$S deps`): on macOS `brew install whisper-cpp ffmpeg`; on Linux it needs ffmpeg from the package manager and builds whisper.cpp into `~/.local/bin`. It also downloads the model (`small.en`, ~500 MB) to `~/.cache/whisper/`. Run deps in the background when the user is mid-call.

Transcribing a 1h call takes a few minutes; run it with `run_in_background` and tell the user it's going.

## Recording notes

- Recording captures the mic plus everything the machine plays (works with headphones or speakers), mixed into one `.m4a`.
- macOS: system audio comes from `scripts/systap.swift` (ScreenCaptureKit), compiled on first use into `~/.cache/call-transcribe/systap`. Needs Xcode command line tools and Screen Recording permission for the terminal app (System Settings > Privacy & Security). If `$S record` warns about the system recorder, only the mic was captured: tell the user which permission is missing.
- Linux uses the PulseAudio/PipeWire default sink's `.monitor` source.
- Meeting apps write their local recording only after the meeting ends, and conversion can take a minute; wait for the `.m4a`/`.mp4` to appear before transcribing.

## Config (env vars, all optional)

- `CALL_TRANSCRIBE_SEARCH`: colon-separated folders searched for the newest recording. Default `~/Documents/Zoom:~/Documents/call-transcripts`. Add your meeting app's local recording folder here (e.g. in `~/.config/.aliases`).
- `CALL_TRANSCRIBE_DIR`: where recordings and transcripts go. Default `~/Documents/call-transcripts`.
- `CALL_TRANSCRIBE_MODEL`: whisper.cpp model name. Default `small.en`; `small` or `medium` for other languages.

## After transcribing

Print the transcript path. If the user asked for a summary, read the `.txt` and give: a short summary, decisions, and action items with owners.
