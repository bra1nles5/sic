# SoundIntercepter

A CLI tool for recording audio from specific apps (Zoom, Spotify, browser, etc.) and the microphone simultaneously. Runs on macOS 14.2+.

## Requirements

- macOS 14.2 (Sonoma) or newer
- Swift 6.0+
- Xcode Command Line Tools
- **Screen & System Audio Recording** permission for the terminal (iTerm2, Terminal.app, etc.)

## Permissions (first run)

Process Audio Tap requires the "Screen & System Audio Recording" permission:

1. System Settings → Privacy & Security → **Screen & System Audio Recording**
2. Click `+` → add your terminal (iTerm2 or Terminal.app)
3. Enable the toggle
4. Fully restart the terminal

Microphone permission is requested automatically on the first recording.

## Build and install

```bash
make install
```

Builds the release binary and installs it as `sic` into `/usr/local/bin`.

```bash
make uninstall  # remove
make build      # build only, without installing
make clean      # clean build artifacts
```

Or run without installing: `swift run SoundIntercepter`.

## Usage

### Launch

```bash
sic
```

An interactive menu opens: first the list of available microphones, then apps with active audio. Space — select/deselect, Enter — start recording.

```
↑↓ move  space toggle  Enter confirm
▶ [✓]   MacBook Pro Microphone
  [ ]   USB Audio Device
  [ ] ♪ Spotify (com.spotify.client)
  [ ]   zoom.us (us.zoom.xos)
```

`♪` — the app is currently playing audio. `Ctrl-C` — stop recording.

### Options

| Flag | Description |
|------|-------------|
| `--apps <bundle,...>` | App bundle IDs, comma-separated; skip the menu |
| `--no-mic` | Do not record the microphone (only with `--apps`) |
| `--out <dir>` | Base folder for recordings (default `~/Documents/sic/`) |
| `--name <label>` | Append a label to the recording folder name |
| `--hide` | Minimal console output |
| `-v` / `--verbose` | Debug output |

### Examples

```bash
sic --apps us.zoom.xos,com.spotify.client
sic --apps us.zoom.xos --no-mic
sic --name standup
sic --apps com.spotify.client --name spotify --out ~/Desktop/recordings
```

### Files

```
~/Documents/sic/
└── 2026-05-20_10-43-36-standup/
    ├── mic.wav                       # microphone (single selected)
    ├── mic_0.wav, mic_1.wav          # if multiple microphones selected
    ├── app_us.zoom.xos.wav           # Zoom audio
    ├── app_com.spotify.client.wav    # Spotify audio
    └── mixed.wav                     # everything combined (stereo mix)
```

## How it works

### Intercepting app audio

macOS 14.2 added **Process Audio Tap** — an API (`AudioHardwareCreateProcessTap`) that lets you subscribe to the audio stream of a specific process. For each app it creates:

1. **CATapDescription** — describes which process to tap
2. **Aggregate Device** — a virtual audio device combining the tap and the real output
3. **IOProc** — a callback for each audio buffer (~100 times/s). The data is deinterleaved and written to a WAV

### Recording the microphone

`AVAudioEngine` with a tap on `inputNode` — the standard Apple approach, which automatically requests microphone permission.

### Mixing

After stopping, `Mixer` combines the tracks into `mixed.wav`: the mono microphone is duplicated into both stereo channels, the apps' stereo tracks are summed, and the result is normalized.

## Known limitations

- macOS 14.2+ is required
- The "Screen & System Audio Recording" permission is required for the terminal (does not require Screen Recording for the user)
- DRM content (Apple Music with a subscription) may not be recorded
