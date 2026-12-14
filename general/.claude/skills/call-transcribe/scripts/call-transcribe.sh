#!/usr/bin/env bash
# Record a call's audio and transcribe it locally with whisper.cpp (macOS and Linux).
# Usage: call-transcribe.sh [toggle] | deps | latest | transcribe <file> | record | stop | status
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
SYSTAP_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/systap.swift"
SYSTAP="$STATE_DIR/systap"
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

cmd_deps() {
  mkdir -p "$MODEL_DIR" "$STATE_DIR" "$OUT_DIR"
  if is_mac; then
    command -v ffmpeg >/dev/null && whisper_bin >/dev/null || brew install whisper-cpp ffmpeg
  else
    command -v ffmpeg >/dev/null || die "install ffmpeg with your package manager (apt/pacman/dnf)"
    whisper_bin >/dev/null || install_whisper_linux
  fi
  [ -s "$MODEL" ] || { curl -fSLo "$MODEL.part" "$MODEL_URL" && mv "$MODEL.part" "$MODEL"; }
  echo "ok: $(whisper_bin), model $MODEL"
}

cmd_latest() {
  find "${RECORDING_DIRS[@]}" -type f \( -iname '*.m4a' -o -iname '*.mp4' -o -iname '*.wav' -o -iname '*.mp3' \) \
    -not -name '*.16k.wav' -not -name '*.mic.wav' -not -name '*.system.wav' -print0 2>/dev/null | xargs -0 ls -t 2>/dev/null | head -1
}

cmd_transcribe() {
  local input="${1:-$(cmd_latest)}"
  [ -n "$input" ] && [ -f "$input" ] || die "no recording found; pass a file path"
  cmd_deps >/dev/null
  local base="$OUT_DIR/$(basename "${input%.*}")"
  local wav="$base.16k.wav"
  ffmpeg -nostdin -loglevel error -y -i "$input" -ar 16000 -ac 1 -c:a pcm_s16le "$wav"
  "$(whisper_bin)" -m "$MODEL" -f "$wav" -otxt -osrt -of "$base" -t "$(getconf _NPROCESSORS_ONLN)" >/dev/null 2>&1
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
  start_bg mic ffmpeg -nostdin -loglevel error -y -f avfoundation -i :default -ac 1 "$base.mic.wav"
  echo "$base.mic.wav" >>"$PARTS_FILE"
  if ! build_systap; then
    echo "warn: could not build the system audio helper (needs Xcode command line tools), recording mic only" >&2
    return
  fi
  start_bg system "$SYSTAP" "$base.system.wav"
  echo "$base.system.wav" >>"$PARTS_FILE"
}

# Linux: mic plus the default sink's monitor, mixed live by ffmpeg.
record_linux() {
  local out=$1 sink
  local inputs=(-f pulse -i default) filter=()
  sink=$(pactl get-default-sink 2>/dev/null || true)
  if [ -n "$sink" ]; then
    inputs+=(-f pulse -i "$sink.monitor")
    filter=(-filter_complex "amix=inputs=2:duration=longest:normalize=0")
  else
    echo "warn: no pulse/pipewire default sink, recording mic only" >&2
  fi
  start_bg mic ffmpeg -nostdin -loglevel error -y "${inputs[@]}" ${filter[@]+"${filter[@]}"} \
    -ac 1 -c:a aac -b:a 64k "$out"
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
  cmd_deps >/dev/null
  rm -f "$PIDS_FILE" "$PARTS_FILE" "$STATE_DIR"/{mic,system}.log
  local out; out="$OUT_DIR/call-$(date +%Y-%m-%d_%H%M).m4a"
  echo "$out" >"$CURRENT_FILE"
  if is_mac; then record_mac "${out%.m4a}"; else record_linux "$out"; fi
  sleep 3
  check_recorders
  echo "recording: $out"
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
  rm -f "$PIDS_FILE"
  out=$(cat "$CURRENT_FILE")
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
  else
    echo "idle; latest recording: $(cmd_latest)"
  fi
}

case "${1:-toggle}" in
  toggle) cmd_toggle ;;
  deps) cmd_deps ;;
  latest) cmd_latest ;;
  transcribe) shift; cmd_transcribe "$@" ;;
  record) cmd_record ;;
  stop) cmd_stop ;;
  status) cmd_status ;;
  *) die "usage: $0 [toggle]|deps|latest|transcribe [file]|record|stop|status" ;;
esac
