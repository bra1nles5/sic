# sound-intercepter

Tools for capturing, processing, and transcribing audio on macOS.

```
sound-intercepter/
├── sic/          # record audio from apps and microphone
├── postproc/     # standalone audio preprocessor
└── transcribe/   # transcription and summary via whisper.cpp + CoreML + ollama
```

---

## Installation on a new laptop

Requirements: macOS 14.2+, Xcode from the App Store, Homebrew.

```bash
brew install ansible
git clone <repo> && cd sound-intercepter
ansible-galaxy collection install -r requirements.yml
ansible-playbook setup.yml --ask-become-pass
```

The playbook installs ffmpeg, cmake, ollama, builds sic, downloads the whisper large-v3 model (~3 GB), builds whisper.cpp with CoreML, and installs all commands into `/usr/local/bin`.

Without the ollama model:
```bash
ansible-playbook setup.yml --ask-become-pass -e pull_ollama_model=false
```

---

## sic — audio recording

Records audio from specific apps (Zoom, Spotify, browser) and microphones simultaneously. Each source is a separate WAV plus a combined mix.

Uses **Process Audio Tap** (macOS 14.2+) — subscribes to the audio stream of a specific process without affecting playback.

```bash
sic                                       # interactive source selector
sic --apps us.zoom.xos,com.spotify.client # skip the menu
sic --name standup                        # append a label to the folder name
sic open                                  # open the recordings folder in Finder
```

Recordings are saved to `~/Documents/sic/<timestamp>/`:
```
mic.wav          # microphone
app_*.wav        # each app separately
mixed.wav        # everything combined
```

**Permissions (first run):** System Settings → Privacy → Screen & System Audio Recording → add your terminal.

→ [sic/README.md](sic/README.md)

---

## transcribe — transcription

Full pipeline: audio normalization → whisper.cpp with CoreML (Apple Neural Engine) → text. Runs locally, no API keys.

```bash
transcribe                       # latest recording from ~/Documents/sic/
transcribe ~/Documents/sic/...  # specific directory
transcribe rec.wav               # specific file
transcribe --lang en             # language (default ru)
transcribe --timestamps          # generate .srt with timecodes
```

The result is saved to `processed/` inside the recording directory:
```
processed/
├── voice.wav      # normalized audio file
├── voice.txt      # transcript
└── voice.srt      # with timecodes (if --timestamps)
```

**Audio pipeline:** highpass 80 Hz → denoise (afftdn) → loudness normalization (EBU R128, −16 LUFS) → silence trim → 16 kHz mono.

---

## summarize — summary

Creates a summary of the transcript via ollama locally.

```bash
summarize                        # latest recording from ~/Documents/sic/
summarize ~/Documents/sic/...   # specific directory
summarize voice.txt              # specific txt file
summarize --model mistral        # a different ollama model
```

Saves the result next to the transcript in `processed/summary.txt`.

Requires a running `ollama serve` and an installed model:
```bash
ollama pull qwen2.5:7b   # ~4 GB, one time
```

---

## postproc — standalone preprocessor

The same audio pipeline as inside `transcribe`, but as a separate script — handy for preprocessing without transcription.

```bash
postproc/postproc.py                          # latest recording
postproc/postproc.py ~/Documents/sic/...      # specific directory
```

→ [postproc/README.md](postproc/README.md)

---

## Data flow

```
Apps (Zoom, Spotify…)        ──┐
                               ├──► sic ──► ~/Documents/sic/<timestamp>/
Microphones                  ──┘                ├── mic.wav / app_*.wav
                                                └── mixed.wav

mixed.wav ──► transcribe ──► processed/voice.txt
                                             │
                                             └──► summarize ──► processed/summary.txt
```

---

## License

Licensed under the Apache License 2.0 — see [LICENSE](LICENSE).

## Acknowledgements

- [whisper.cpp](https://github.com/ggerganov/whisper.cpp) (MIT) — cloned and built locally by `transcribe/setup.sh`; not bundled in this repository.
- [ollama](https://github.com/ollama/ollama) — local LLM runtime for `summarize`.
