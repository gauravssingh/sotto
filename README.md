# Sotto

**Sotto** is a lightweight, 100% local macOS menu bar dictation and audio transcription app powered by [tinyasr](https://github.com/dkaraush/tinyasr) (INT4 Zipformer models).

Everything runs on-device on Apple Silicon with zero cloud calls, zero telemetry, and no external Swift package dependencies.

## Screenshots

| Home | Live Recording |
| :---: | :---: |
| ![Sotto Home](docs/screenshots/home.png) | ![Sotto Recording](docs/screenshots/recording.png) |

| Completed Transcript & History | Settings |
| :---: | :---: |
| ![Sotto History & Transcript](docs/screenshots/history.png) | ![Sotto Settings](docs/screenshots/settings.png) |

## Features

- **Menu bar service:** Stays alive in your top bar even when the window is closed, with optional **Launch at Login** and **Start in menu bar only**.
- **Global dictation:** System-wide hotkey (`⌥ Space`, `⌃ Space`, `⌘ ⇧ Space`, `⌥ D`, or `F5`) in **Toggle** or **Push-to-Talk (hold)** mode.
- **Floating dictation HUD:** Non-activating pill overlay with a live RMS waveform and timer that never steals focus from the app you're typing in.
- **Auto-paste:** Simulates `⌘V` into the active app and restores your previous clipboard (with clear Accessibility permission status and deep link to System Settings).
- **Audio file transcription:** Drag and drop or import iPhone Voice Memos (`.m4a`, `.mp3`, `.wav`, `.aiff`), preview metadata, cancel mid-run, edit output, play back audio, and jump to clickable **segment timestamps**.
- **Auto language detection:** Powered by `tinylid` + Silero VAD across 75+ languages.
- **Local history:** Searchable transcript history stored solely on disk at `~/Library/Application Support/Sotto/history.json`.
- **Live performance metrics:** Model load time, resident memory (RSS), realtime factor (`× RT`), chunk latency, and Time to First Word (TTFW) in a compact popover.
- **CLI companion:** `build/sotto-cli` for fast batch or scripted transcription.

## Requirements

- macOS 14+ (Apple Silicon recommended)
- Rust toolchain (`cargo`, `rustc`) to build `libtinyasr.a`
- Xcode Command Line Tools (`swiftc`, `codesign`)

## Setup & Build

```bash
# 1. Clone and build upstream tinyasr + unpack default models (defaults to ../tinyasr)
./scripts/setup.sh

# 2. Build Sotto.app and sotto-cli
./scripts/build.sh

# 3. Run unit + end-to-end tests
./scripts/run_tests.sh

# 4. Launch
open build/Sotto.app
```

You can also point to an existing `tinyasr` checkout with `TINYASR_DIR=/path/to/tinyasr ./scripts/build.sh`.

## CLI Usage

```bash
# Auto-detect language
./build/sotto-cli ~/Downloads/voice-note.m4a auto

# Explicit language
./build/sotto-cli ~/Downloads/voice-note.m4a en
```

## License & Attribution

Sotto is licensed under the [Apache License 2.0](LICENSE). See [NOTICE](NOTICE) for full third-party attribution:

- **Speech Engine & Models:** [`dkaraush/tinyasr`](https://github.com/dkaraush/tinyasr) (Apache License 2.0) and [`TelegramMessenger/TinyASR`](https://huggingface.co/TelegramMessenger/TinyASR).
- **Training Corpus Attribution:** Upstream `tinyasr` models were trained primarily on [YODAS v3](https://huggingface.co/datasets/espnet/yodas3) (ESPnet, [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)).
- **Voice Activity Detection:** [Silero VAD](https://github.com/snakers4/silero-vad) (MIT).
