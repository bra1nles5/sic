# postproc

Preprocessor for `sic` recordings before transcription. Takes `mixed.wav` (or `mic*.wav`), runs it through an ffmpeg pipeline, and puts the result into `processed/`.

## Requirements

- Python 3.10+
- `ffmpeg` in PATH (`brew install ffmpeg`)

## Usage

```bash
./postproc.py                                          # latest recording from ~/Documents/sic/
./postproc.py ~/Documents/sic/2026-05-22_10-43-36      # specific directory
./postproc.py -v                                       # verbose ffmpeg
```

## Pipeline

| Step | What it does |
|------|--------------|
| `highpass=f=80` | Cuts low-frequency noise (hum, rumble, breathing) |
| `afftdn=nf=-20` | FFT-based broadband noise reduction |
| `speechnorm` | Dynamically boosts quiet speech |
| `loudnorm=I=-16:TP=-1.5:LRA=11` | EBU R128 loudness normalization (-16 LUFS) |
| `silenceremove` × 2 | Trims silence at the start and end |
| `-ar 16000 -ac 1` | Resample to 16 kHz mono — optimal for Whisper |

## Input/output

| Input in directory | Output |
|--------------------|--------|
| `mixed.wav` | `processed/voice.wav` |
| `mic.wav` | `processed/voice.wav` |
| `mic_0.wav`, `mic_1.wav`, … | `processed/voice_0.wav`, `processed/voice_1.wav`, … |

If `mixed.wav` is present, only it is processed (it already contains the mix of mic and apps).
