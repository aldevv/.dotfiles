#!/usr/bin/env python3
"""Joins per-chunk whisper output into <base>.txt and <base>.srt, shifting SRT times by each chunk's start.

Usage: merge-chunks.py <base> <chunk1.wav> <chunk2.wav> ...
"""
import re
import sys
import wave
from pathlib import Path

SILENCE = "[BLANK_AUDIO]"
TIME = re.compile(r"(\d+):(\d+):(\d+),(\d+)")


def seconds(match):
    h, m, s, ms = map(int, match.groups())
    return h * 3600 + m * 60 + s + ms / 1000


def stamp(total):
    ms = round(total * 1000)
    h, ms = divmod(ms, 3_600_000)
    m, ms = divmod(ms, 60_000)
    s, ms = divmod(ms, 1000)
    return f"{h:02}:{m:02}:{s:02},{ms:03}"


def duration(wav_path):
    with wave.open(str(wav_path)) as w:
        return w.getnframes() / w.getframerate()


def main():
    base, chunks = sys.argv[1], [Path(c) for c in sys.argv[2:]]
    texts, cues, offset = [], [], 0.0
    for chunk in chunks:
        txt, srt = chunk.with_suffix(".txt"), chunk.with_suffix(".srt")
        if txt.exists():
            texts.append(txt.read_text().replace(SILENCE, "").strip())
        if srt.exists():
            for block in srt.read_text().strip().split("\n\n"):
                lines = block.splitlines()
                if len(lines) < 3:
                    continue
                timing = TIME.sub(lambda m: stamp(seconds(m) + offset), lines[1])
                cues.append((timing, lines[2:]))
        offset += duration(chunk)
    Path(f"{base}.txt").write_text("\n".join(t for t in texts if t) + "\n")
    Path(f"{base}.srt").write_text(
        "".join(f"{i}\n{timing}\n" + "\n".join(body) + "\n\n" for i, (timing, body) in enumerate(cues, 1))
    )


if __name__ == "__main__":
    main()
