# transcribe

Transcription via [whisper.cpp](https://github.com/ggerganov/whisper.cpp) with CoreML (Apple Neural Engine).

## First run (one time)

```bash
./setup.sh
```

What it does: clones whisper.cpp, downloads the large-v3 model (~3 GB), generates the CoreML version (~10 min), builds the binary with CoreML.

## Usage

```bash
./transcribe.py                                        # latest recording from ~/Documents/sic/
./transcribe.py ~/Documents/sic/2026-05-22_10-43-36   # specific directory
./transcribe.py --lang en                              # English
./transcribe.py --lang auto                            # auto-detect language
./transcribe.py -v                                     # verbose
```

Input: `processed/voice.wav` (or `voice_*.wav`)  
Output: `processed/voice.txt` + `processed/voice.srt`

## Requirements

- macOS (Apple Silicon for CoreML)
- Python 3.10+, cmake (`brew install cmake`)
- `coremltools` (installed automatically by setup.sh)
