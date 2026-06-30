#!/usr/bin/env python3
"""Transcribe processed/voice*.wav via whisper.cpp with CoreML.

Usage:
  transcribe.py                       # latest recording from ~/Documents/sic/
  transcribe.py <dir>                 # specific recording directory
  transcribe.py --lang en             # language (default ru)
  transcribe.py -v                    # verbose

Input:  <dir>/processed/voice*.wav
Output: <dir>/processed/voice*.txt + voice*.srt
"""
from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

SCRIPT_DIR = Path(__file__).parent
WHISPER_BIN = SCRIPT_DIR / "whisper.cpp" / "build" / "bin" / "whisper-cli"
WHISPER_MODEL = SCRIPT_DIR / "whisper.cpp" / "models" / "ggml-large-v3.bin"
DEFAULT_BASE = Path.home() / "Documents" / "sic"


def latest_recording(base: Path) -> Path | None:
    if not base.is_dir():
        return None
    dirs = [d for d in base.iterdir() if d.is_dir()]
    return max(dirs, key=lambda d: d.stat().st_mtime) if dirs else None


def select_inputs(rec_dir: Path) -> list[Path]:
    proc = rec_dir / "processed"
    if not proc.is_dir():
        return []
    voice = proc / "voice.wav"
    if voice.is_file():
        return [voice]
    return sorted(proc.glob("voice_*.wav"))


def run_whisper(src: Path, lang: str, verbose: bool) -> None:
    out_prefix = src.parent / src.stem
    cmd = [
        str(WHISPER_BIN),
        "-m", str(WHISPER_MODEL),
        "-f", str(src),
        "-l", lang,
        "-otxt", "-osrt",
        "-of", str(out_prefix),
        "--print-progress",
    ]
    subprocess.run(cmd, check=True, stderr=None if verbose else subprocess.DEVNULL)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Transcribe sic recordings via whisper.cpp."
    )
    parser.add_argument("dir", nargs="?",
                        help="recording directory (default — latest in ~/Documents/sic)")
    parser.add_argument("--lang", default="ru",
                        help="language (ru, en, auto — default ru)")
    parser.add_argument("-v", "--verbose", action="store_true",
                        help="verbose whisper.cpp output")
    args = parser.parse_args()

    if not WHISPER_BIN.exists():
        print(f"error: whisper.cpp binary not found\nRun: transcribe/setup.sh", file=sys.stderr)
        return 1
    if not WHISPER_MODEL.exists():
        print(f"error: model ggml-large-v3.bin not found\nRun: transcribe/setup.sh", file=sys.stderr)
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
        print(
            f"error: no processed/voice*.wav in {rec_dir}\n"
            f"Run first: postproc/postproc.py",
            file=sys.stderr,
        )
        return 1

    for src in inputs:
        print(f"  {src.name} → {src.stem}.txt / {src.stem}.srt  [lang={args.lang}]")
        run_whisper(src, args.lang, args.verbose)

    print(f"done → {rec_dir / 'processed'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
