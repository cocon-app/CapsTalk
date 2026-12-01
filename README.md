# CapsTalk

**Caps + Push-to-Talk** — Turn your Mac's `Caps Lock` key into a physical walkie-talkie button for vibe coding.

Press `Caps Lock` to speak (physical green LED lights up), release or press again to transcribe **100% locally on Apple Silicon** and auto-send (`Enter`).  
**Free, open-source, offline, zero subscriptions, zero API keys.**

---

## Features

- **Physical Caps Lock LED Sync**: Your MacBook's green Caps Lock lamp lights up while speaking and turns off automatically on send.
- **Uninterrupted On-Device AI (`WhisperKit`)**: Runs OpenAI Whisper models natively on Apple Silicon Neural Engine — never cuts off mid-sentence and handles Japanese + English technical terms cleanly. Also includes a zero-download **macOS Built-in Dictation** mode.
- **Flexible Trigger Modes**:
  - **Hold (Push-to-Talk)**: Hold to speak, release to send.
  - **Toggle**: Tap once to start hands-free, tap again to send.
  - **Hybrid**: Short tap for hands-free, hold for push-to-talk.
- **Instant Escape Hatches**:
  - Press **`Esc`** while recording to cancel immediately.
  - Hold **`Shift`** while finishing to paste into the input box **without pressing `Enter`** so you can edit first.
- **Minimal Floating Pill**: Compact green waveform & timer at the bottom (or top) edge of your screen — never blocks chat inputs.
- **Works Everywhere**: Antigravity, Cursor, Claude Code, ChatGPT, Slack, Terminal, browsers — any text box on macOS.

---

## Requirements

- macOS 14 (Sonoma) or later
- Apple Silicon Mac recommended for `WhisperKit`

## Build & Run

```bash
# Build CapsTalk.app
./scripts/build_app.sh
open dist/CapsTalk.app

# Build distributable CapsTalk.dmg
./scripts/build_dmg.sh
```

## Permissions

On first launch, grant:
1. **Accessibility** — to paste transcribed text and press `Enter`.
2. **Input Monitoring** — to detect physical `Caps Lock` press/release cleanly.
3. **Microphone** — only for local `WhisperKit` transcription (audio never leaves your Mac).

## License

MIT
