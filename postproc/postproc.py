#!/usr/bin/env python3
"""Normalize sic recordings for transcription.

Pipeline: highpass 80Hz → afftdn (denoise) → speechnorm → loudnorm (-16 LUFS)
          → silence trim (both ends) → 16 kHz mono WAV.

Usage:
  postproc.py                       # latest recording from ~/Documents/sic/
  postproc.py <dir>                 # specific recording directory
  postproc.py -v                    # verbose ffmpeg
"""
from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "transcribe"))
from sic_filters import FILTERS

DEFAULT_BASE = Path.home() / "Documents" / "sic"


def latest_recording(base: Path) -> Path | None:
    if not base.is_dir():
        return None
    dirs = [d for d in base.iterdir() if d.is_dir() and d.name != "processed"]
    return max(dirs, key=lambda d: d.stat().st_mtime) if dirs else None


def select_inputs(rec_dir: Path) -> list[tuple[Path, str]]:
    mixed = rec_dir / "mixed.wav"
    if mixed.is_file():
        return [(mixed, "voice.wav")]

    mic = rec_dir / "mic.wav"
    if mic.is_file():
        return [(mic, "voice.wav")]

    mics = sorted(rec_dir.glob("mic_*.wav"))
    if mics:
        return [(p, f"voice_{p.stem.split('_', 1)[1]}.wav") for p in mics]

    return []


def run_ffmpeg(src: Path, dst: Path, verbose: bool) -> None:
    cmd = ["ffmpeg", "-y"]
    if not verbose:
        cmd += ["-loglevel", "error"]
    cmd += [
        "-i", str(src),
        "-af", FILTERS,
        "-ar", "16000",
        "-ac", "1",
        str(dst),
    ]
    subprocess.run(cmd, check=True)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Normalize sic recordings for transcription."
    )
    parser.add_argument("dir", nargs="?",
                        help="recording directory (default — latest in ~/Documents/sic)")
    parser.add_argument("-v", "--verbose", action="store_true",
                        help="verbose ffmpeg")
    args = parser.parse_args()

    if not shutil.which("ffmpeg"):
        print("error: ffmpeg not found in PATH (brew install ffmpeg)", file=sys.stderr)
        return 1

    if args.dir:
        rec_dir = Path(args.dir).expanduser().resolve()
        if not rec_dir.is_dir():
            print(f"error: {rec_dir} is not a directory", file=sys.stderr)
            return 1
    else:
        rec_dir = latest_recording(DEFAULT_BASE)
        if rec_dir is None:
            print(f"error: no recordings in {DEFAULT_BASE}", file=sys.stderr)
            return 1
        print(f"using latest: {rec_dir}")

    inputs = select_inputs(rec_dir)
    if not inputs:
        print(f"error: no mixed.wav or mic*.wav in {rec_dir}", file=sys.stderr)
        return 1

    out_dir = rec_dir / "processed"
    out_dir.mkdir(exist_ok=True)

    for src, out_name in inputs:
        dst = out_dir / out_name
        print(f"  {src.name} → processed/{out_name}")
        run_ffmpeg(src, dst, args.verbose)

    print(f"done → {out_dir}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
