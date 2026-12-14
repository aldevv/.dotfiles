#!/usr/bin/env bash
# Record a call's audio and transcribe it locally with whisper.cpp (macOS and Linux).
# Usage: call-transcribe.sh [toggle] | deps | check | tray | latest | transcribe <file> | record | stop | status
set -euo pipefail

MODEL_NAME="${CALL_TRANSCRIBE_MODEL:-small.en}"
MODEL_DIR="$HOME/.cache/whisper"
MODEL="$MODEL_DIR/ggml-$MODEL_NAME.bin"
MODEL_URL="https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-$MODEL_NAME.bin"
OUT_DIR="${CALL_TRANSCRIBE_DIR:-$HOME/Documents/call-transcripts}"
STATE_DIR="$HOME/.cache/call-transcribe"
PIDS_FILE="$STATE_DIR/pids"    # one recorder pid per line
PARTS_FILE="$STATE_DIR/parts"  # per-source files to mix on stop (macOS)
CURRENT_FILE="$STATE_DIR/current"
TRANSCRIBING_FILE="$STATE_DIR/transcribing"  # "<pid> <input>" while whisper runs, for the tray and the lock
SOURCES_FILE="$STATE_DIR/sources"  # what the current recording captures, for status
MIC="${CALL_TRANSCRIBE_MIC:-default}"
CHUNK_SECS="${CALL_TRANSCRIBE_CHUNK_SECS:-300}"
CHUNKED_FILE="$STATE_DIR/chunked"     # base path of the live recording's 16 kHz chunks (Linux)
WORKER_PID_FILE="$STATE_DIR/worker.pid"
PROGRESS_FILE="$STATE_DIR/progress"   # "<chunks transcribed>/<chunks recorded>", for the tray
MERGE_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/merge-chunks.py"
SYSTAP_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/systap.swift"
SYSTAP="$STATE_DIR/systap"
TRAY_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/rec-tray.py"
TRAY_PID_FILE="$STATE_DIR/tray.pid"
# Folders searched for the newest recording, colon-separated. Default: Zoom's local
# recording folder (same path on macOS and Linux) plus this skill's own output folder.
IFS=: read -r -a RECORDING_DIRS <<<"${CALL_TRANSCRIBE_SEARCH:-$HOME/Documents/Zoom:$OUT_DIR}"

die() { echo "error: $*" >&2; exit 1; }
is_mac() { [ "$(uname -s)" = "Darwin" ]; }

whisper_bin() {
  for b in whisper-cli whisper-cpp main; do
    command -v "$b" >/dev/null 2>&1 && { command -v "$b"; return; }
  done
  [ -x "$HOME/.local/bin/whisper-cli" ] && { echo "$HOME/.local/bin/whisper-cli"; return; }
  return 1
}

install_whisper_linux() {
  command -v cmake >/dev/null && command -v git >/dev/null || die "need cmake and git to build whisper.cpp"
  local src="$STATE_DIR/whisper.cpp"
  [ -d "$src" ] || git clone --depth 1 https://github.com/ggml-org/whisper.cpp "$src"
  cmake -S "$src" -B "$src/build" -DCMAKE_BUILD_TYPE=Release >/dev/null
  cmake --build "$src/build" -j --config Release --target whisper-cli >/dev/null
  mkdir -p "$HOME/.local/bin"
  cp "$src/build/bin/whisper-cli" "$HOME/.local/bin/whisper-cli"
}

# Recording only needs ffmpeg; never make a live call wait on the whisper build or model download.
recording_deps() {
  mkdir -p "$STATE_DIR" "$OUT_DIR"
  command -v ffmpeg >/dev/null && return
  if is_mac; then brew install ffmpeg; else die "install ffmpeg with your package manager (apt/pacman/dnf)"; fi
}

cmd_deps() {
  recording_deps
  mkdir -p "$MODEL_DIR"
  if is_mac; then
    whisper_bin >/dev/null || brew install whisper-cpp
  else
    whisper_bin >/dev/null || install_whisper_linux
  fi
  [ -s "$MODEL" ] || { curl -fSL -C - -o "$MODEL.part" "$MODEL_URL" && mv "$MODEL.part" "$MODEL"; }
  echo "ok: $(whisper_bin), model $MODEL"
}

is_transcriber_ready() { whisper_bin >/dev/null && [ -s "$MODEL" ]; }

# PipeWire without the pulseaudio-utils client has no pactl: fall back to wpctl.
default_sink() {
  pactl get-default-sink 2>/dev/null && return
  wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | sed -n 's/.*node\.name = "\(.*\)"/\1/p'
}

# Peak level of a 2s capture from one pulse source, e.g. "-23.1 dB".
source_peak() {
  ffmpeg -hide_banner -nostdin -f pulse -i "$1" -t 2 -af volumedetect -f null - 2>&1 \
    | sed -n 's/.*max_volume: //p'
}

# Pre-flight: reports what a recording would capture and whether transcription is ready.
cmd_check() {
  local ok=1 sink
  command -v ffmpeg >/dev/null && echo "ffmpeg: ok" || { echo "ffmpeg: MISSING"; ok=0; }
  if is_transcriber_ready; then echo "transcriber: ok ($(whisper_bin), $MODEL_NAME)"; else echo "transcriber: not installed yet, run: $0 deps"; ok=0; fi
  if is_mac; then
    echo "mic: avfoundation :$MIC"
    build_systap && echo "system audio: systap built (needs Screen Recording permission)" || { echo "system audio: systap build FAILED (Xcode CLT?)"; ok=0; }
  else
    echo "mic: $MIC, 2s peak $(source_peak "$MIC")"
    sink=$(default_sink)
    if [ -n "$sink" ]; then echo "system audio: $sink.monitor, 2s peak $(source_peak "$sink.monitor")"
    else echo "system audio: NO default sink found, would record mic only"; ok=0; fi
    echo "available sources (set CALL_TRANSCRIBE_MIC to pick a mic):"
    ffmpeg -hide_banner -sources pulse 2>/dev/null | grep -v '\.monitor' | sed -n 's/^[* ] *\([^ ]*\) \[\(.*\)\].*/  \1  (\2)/p'
  fi
  [ "$ok" = 1 ] && echo "ready" || echo "NOT ready"
}

cmd_latest() {
  find "${RECORDING_DIRS[@]}" -type f \( -iname '*.m4a' -o -iname '*.mp4' -o -iname '*.wav' -o -iname '*.mp3' \) \
    -not -name '*.16k.wav' -not -name '*.chunk[0-9]*' -not -name '*.mic.wav' -not -name '*.system.wav' -print0 2>/dev/null | xargs -0 ls -t 2>/dev/null | head -1
}

# Marks a transcription as running; refuses a second one while another process holds it.
mark_transcribing() {
  local holder
  holder=$(cut -d' ' -f1 "$TRANSCRIBING_FILE" 2>/dev/null || true)
  if [ -n "$holder" ] && [ "$holder" != "$$" ] && kill -0 "$holder" 2>/dev/null; then
    die "already transcribing $(cut -d' ' -f2- "$TRANSCRIBING_FILE") (pid $holder)"
  fi
  echo "$$ $1" >"$TRANSCRIBING_FILE"
  trap 'rm -f "$TRANSCRIBING_FILE"' EXIT
}

physical_cores() {
  if is_mac; then sysctl -n hw.physicalcpu; return; fi
  lscpu -p=core 2>/dev/null | grep -v '^#' | sort -u | wc -l
}

# Greedy decoding (beam 1) on physical cores won a benchmark on real call audio: 1.75x faster
# than whisper's beam 5 for ~95% the same words. CALL_TRANSCRIBE_BEAM=5 trades speed back for accuracy.
whisper_args() {
  local beam="${CALL_TRANSCRIBE_BEAM:-1}"
  echo -m "$MODEL" -bs "$beam" -bo "$beam"
}

cmd_transcribe() {
  local input="${1:-$(cmd_latest)}"
  [ -n "$input" ] && [ -f "$input" ] || die "no recording found; pass a file path"
  mark_transcribing "$input"
  cmd_tray >/dev/null
  cmd_deps >/dev/null
  local base="$OUT_DIR/$(basename "${input%.*}")"
  local wav="$base.16k.wav"
  ffmpeg -nostdin -loglevel error -y -i "$input" -ar 16000 -ac 1 -c:a pcm_s16le "$wav"
  # shellcheck disable=SC2046
  "$(whisper_bin)" $(whisper_args) -f "$wav" -otxt -osrt -of "$base" -t "$(physical_cores)" -pp \
    >/dev/null 2>"$STATE_DIR/whisper.log"
  rm -f "$wav"
  echo "$base.txt"
}

# Builds the ScreenCaptureKit helper that records macOS system audio (rebuilt when the source changes).
build_systap() {
  [ "$SYSTAP" -nt "$SYSTAP_SRC" ] && return
  swiftc -O -o "$SYSTAP" "$SYSTAP_SRC" >/dev/null 2>&1
}

# Runs a recorder in the background, logging to $STATE_DIR/<name>.log.
start_bg() {
  local name=$1; shift
  nohup "$@" >"$STATE_DIR/$name.log" 2>&1 &
  echo $! >>"$PIDS_FILE"
}

# macOS: mic via ffmpeg and system audio via systap, as separate files mixed on stop.
record_mac() {
  local base=$1
  start_bg mic ffmpeg -nostdin -loglevel error -y -f avfoundation -i ":$MIC" -ac 1 "$base.mic.wav"
  echo "$base.mic.wav" >>"$PARTS_FILE"
  if ! build_systap; then
    echo "warn: could not build the system audio helper (needs Xcode command line tools), recording mic only" >&2
    echo "mic only ($MIC)" >"$SOURCES_FILE"
    return
  fi
  start_bg system "$SYSTAP" "$base.system.wav"
  echo "$base.system.wav" >>"$PARTS_FILE"
  echo "mic ($MIC) + system audio (systap)" >"$SOURCES_FILE"
}

# Linux: mic plus the default sink's monitor, mixed live by ffmpeg.
record_linux() {
  local out=$1 sink
  local inputs=(-f pulse -i "$MIC") filter=()
  sink=$(default_sink || true)
  if [ -n "$sink" ]; then
    inputs+=(-f pulse -i "$sink.monitor")
    filter=(-filter_complex "amix=inputs=2:duration=longest:normalize=0")
    echo "mic ($MIC) + system audio ($sink.monitor)" >"$SOURCES_FILE"
  else
    echo "warn: no pulse/pipewire default sink, recording mic only" >&2
    echo "mic only ($MIC)" >"$SOURCES_FILE"
  fi
  start_bg mic ffmpeg -nostdin -loglevel error -y "${inputs[@]}" ${filter[@]+"${filter[@]}"} \
    -ac 1 -ar 16000 -c:a pcm_s16le -f segment -segment_time "$CHUNK_SECS" "${out%.m4a}.chunk%03d.wav"
  echo "${out%.m4a}" >"$CHUNKED_FILE"
  nohup "$0" chunker "${out%.m4a}" >"$STATE_DIR/worker.log" 2>&1 &
  echo $! >"$WORKER_PID_FILE"
}

chunk_files() { ls "$1".chunk[0-9][0-9][0-9].wav 2>/dev/null || true; }

# Transcribes one finished chunk. While the call runs it stays out of the way: lowest
# priority and 2 threads. After stop it gets every physical core.
transcribe_chunk() {
  local chunk=$1 threads=2 prio=19
  is_recording || { threads=$(physical_cores); prio=0; }
  # shellcheck disable=SC2046
  nice -n "$prio" "$(whisper_bin)" $(whisper_args) -f "$chunk" -otxt -osrt -of "${chunk%.wav}" -t "$threads" \
    >/dev/null 2>>"$STATE_DIR/worker.log" && touch "${chunk%.wav}.done"
}

# Background worker: transcribes each chunk once the recorder has moved on to the next one,
# and exits when the recording has stopped and every chunk is done.
cmd_chunker() {
  local base=$1 chunk chunks newest pending
  while true; do
    chunks=$(chunk_files "$base")
    newest=$(echo "$chunks" | tail -1)
    pending=0
    for chunk in $chunks; do
      [ -f "${chunk%.wav}.done" ] && continue
      if [ "$chunk" = "$newest" ] && is_recording; then continue; fi
      pending=1
      is_transcriber_ready || { sleep 10; break; }
      transcribe_chunk "$chunk"
      echo "$(ls "$base".chunk*.done 2>/dev/null | wc -l)/$(chunk_files "$base" | wc -l)" >"$PROGRESS_FILE"
    done
    [ "$pending" = 0 ] && ! is_recording && return 0
    [ "$pending" = 0 ] && sleep 5
  done
}

# Joins the chunks into the final .m4a, .txt and .srt, then deletes them.
merge_chunks() {
  local base=$1 list="$STATE_DIR/concat.txt" chunk
  : >"$list"
  for chunk in $(chunk_files "$base"); do echo "file '$chunk'" >>"$list"; done
  [ -s "$list" ] || die "no audio was recorded"
  ffmpeg -nostdin -loglevel error -y -f concat -safe 0 -i "$list" -c:a aac -b:a 64k "$base.m4a"
  python3 "$MERGE_SRC" "$base" $(chunk_files "$base")
  rm -f "$list" "$base".chunk[0-9][0-9][0-9].{wav,txt,srt,done}
}

# Lets the chunk worker finish what's left at full speed, then merges.
finish_chunked() {
  local base=$1 worker
  worker=$(cat "$WORKER_PID_FILE" 2>/dev/null || true)
  [ -n "$worker" ] && while kill -0 "$worker" 2>/dev/null; do sleep 1; done
  cmd_deps >/dev/null
  cmd_chunker "$base"
  merge_chunks "$base"
  rm -f "$CHUNKED_FILE" "$WORKER_PID_FILE" "$PROGRESS_FILE"
  echo "$base.txt"
}

# First python that has pystray + Pillow: the shared trays venv, then the system python.
tray_python() {
  local py
  for py in "$HOME/.local/share/trays-venv/bin/python" python3; do
    "$py" -c 'import pystray, PIL' >/dev/null 2>&1 && { echo "$py"; return; }
  done
  return 1
}

# Shows the recording/transcribing indicator in the system tray; it exits on its own when both are done.
cmd_tray() {
  local py
  # pystray's default appindicator backend isn't installed on GNOME/Xorg; the GTK one is.
  is_mac || export PYSTRAY_BACKEND="${PYSTRAY_BACKEND:-gtk}"
  py=$(tray_python) || { echo "note: no tray icon (needs python with pystray and Pillow)"; return 0; }
  if [ -f "$TRAY_PID_FILE" ] && kill -0 "$(cat "$TRAY_PID_FILE")" 2>/dev/null; then
    echo "tray: icon already shown"
    return 0
  fi
  setsid "$py" "$TRAY_SRC" >"$STATE_DIR/tray.log" 2>&1 </dev/null &
  echo $! >"$TRAY_PID_FILE"
  echo "tray: icon shown (green OK = mic + system audio, orange MIC = mic only, red ! = recorder died)"
}

is_recording() {
  [ -f "$PIDS_FILE" ] || return 1
  while read -r pid; do kill -0 "$pid" 2>/dev/null && return 0; done <"$PIDS_FILE"
  return 1
}

# Fails if every recorder died; warns with the log of any that did.
check_recorders() {
  local alive=0 name
  for name in mic system; do
    [ -f "$STATE_DIR/$name.log" ] && [ -s "$STATE_DIR/$name.log" ] && \
      grep -qiE "error|denied|stopped|permission" "$STATE_DIR/$name.log" && \
      echo "warn: $name recorder: $(tail -1 "$STATE_DIR/$name.log")" >&2
  done
  while read -r pid; do kill -0 "$pid" 2>/dev/null && alive=$((alive + 1)); done <"$PIDS_FILE"
  [ "$alive" -gt 0 ] || die "no recorder is running"
}

cmd_record() {
  is_recording && die "already recording: $(cat "$CURRENT_FILE")"
  recording_deps
  rm -f "$PIDS_FILE" "$PARTS_FILE" "$SOURCES_FILE" "$CHUNKED_FILE" "$PROGRESS_FILE" "$STATE_DIR"/{mic,system}.log
  local out; out="$OUT_DIR/call-$(date +%Y-%m-%d_%H%M).m4a"
  echo "$out" >"$CURRENT_FILE"
  if is_mac; then record_mac "${out%.m4a}"; else record_linux "$out"; fi
  sleep 3
  check_recorders
  echo "recording: $out"
  echo "sources: $(cat "$SOURCES_FILE")"
  cmd_tray
  if ! is_transcriber_ready; then
    nohup "$0" deps >"$STATE_DIR/deps.log" 2>&1 &
    echo "installing the transcriber in the background (log: $STATE_DIR/deps.log)"
  fi
}

# Mixes the per-source part files into the final recording and deletes them.
mix_parts() {
  local out=$1 part inputs=() count=0
  while read -r part; do
    [ -s "$part" ] || continue
    inputs+=(-i "$part"); count=$((count + 1))
  done <"$PARTS_FILE"
  [ "$count" -gt 0 ] || die "no audio was recorded"
  ffmpeg -nostdin -loglevel error -y "${inputs[@]}" \
    -filter_complex "amix=inputs=$count:duration=longest:normalize=0" -ac 1 -c:a aac -b:a 64k "$out"
  xargs rm -f <"$PARTS_FILE"
  rm -f "$PARTS_FILE"
}

cmd_stop() {
  [ -f "$PIDS_FILE" ] || die "not recording"
  local pid out
  while read -r pid; do kill -INT "$pid" 2>/dev/null || true; done <"$PIDS_FILE"
  while read -r pid; do
    while kill -0 "$pid" 2>/dev/null; do sleep 0.5; done
  done <"$PIDS_FILE"
  out=$(cat "$CURRENT_FILE")
  mark_transcribing "$out"
  rm -f "$PIDS_FILE"
  cmd_tray >/dev/null
  if [ -f "$CHUNKED_FILE" ]; then finish_chunked "$(cat "$CHUNKED_FILE")"; return; fi
  [ -f "$PARTS_FILE" ] && mix_parts "$out"
  cmd_transcribe "$out"
}

# Default action: start recording when idle, stop and transcribe when recording.
cmd_toggle() {
  if is_recording; then cmd_stop; else cmd_record; fi
}

cmd_status() {
  if is_recording; then
    echo "recording: $(cat "$CURRENT_FILE")"
    [ -f "$SOURCES_FILE" ] && echo "sources: $(cat "$SOURCES_FILE")"
    echo "elapsed: $(ps -o etime= -p "$(head -1 "$PIDS_FILE")" | tr -d ' ')"
  else
    echo "idle; latest recording: $(cmd_latest)"
  fi
}

case "${1:-toggle}" in
  toggle) cmd_toggle ;;
  deps) cmd_deps ;;
  check) cmd_check ;;
  chunker) shift; cmd_chunker "$1" ;;
  tray) cmd_tray ;;
  latest) cmd_latest ;;
  transcribe) shift; cmd_transcribe "$@" ;;
  record) cmd_record ;;
  stop) cmd_stop ;;
  status) cmd_status ;;
  *) die "usage: $0 [toggle]|deps|check|tray|latest|transcribe [file]|record|stop|status" ;;
esac
