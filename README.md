# CapsTalk

<p align="center">
  <img src="docs/ogp.png" alt="CapsTalk — Caps Lock as a Walkie-Talkie for Vibe Coding" width="760">
</p>

<p align="center">
  <a href="https://github.com/cocon-app/CapsTalk/releases/latest/download/CapsTalk.dmg"><img alt="Download CapsTalk.dmg" src="https://img.shields.io/badge/Download-CapsTalk.dmg-38eb73?style=for-the-badge&labelColor=111111"></a>
  <a href="https://cocon-app.github.io/CapsTalk/"><img alt="Website" src="https://img.shields.io/badge/Website-Live%20Demo-38eb73?style=for-the-badge&labelColor=111111"></a>
</p>

<p align="center">
  <a href="https://github.com/cocon-app/CapsTalk/actions/workflows/ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/cocon-app/CapsTalk/ci.yml?branch=main&style=flat-square&label=CI&labelColor=111111&color=38eb73"></a>
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-38eb73?style=flat-square&labelColor=111111">
  <img alt="Apple Notarized" src="https://img.shields.io/badge/Apple-Notarized-38eb73?style=flat-square&labelColor=111111">
  <a href="https://github.com/cocon-app/CapsTalk/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/cocon-app/CapsTalk/total?style=flat-square&labelColor=111111&color=38eb73"></a>
  <a href="LICENSE"><img alt="MIT License" src="https://img.shields.io/badge/License-MIT-38eb73?style=flat-square&labelColor=111111"></a>
</p>

<p align="center">
  <a href="README.ja.md">日本語 README</a> · <a href="https://cocon-app.github.io/CapsTalk/">Website & Interactive Demo</a>
</p>

---

**CapsTalk** turns your MacBook's underused `Caps Lock` key into a physical walkie-talkie button for AI coding agents and chat apps.

* **Press `Caps Lock`** → Physical green LED lights up + minimal waveform pill appears at the bottom edge.
* **Release / Press `Caps Lock` again** → Transcribes 100% locally on Apple Silicon and automatically sends (`Enter`).
* **Press `Shift` while recording** → Pastes into the input box **without sending** so you can edit first.

**Free, open-source, signed & Apple notarized, zero subscriptions, zero API keys.**

---

## Why CapsTalk?

- **Physical Caps Lock LED Sync**: Your keyboard's green Caps Lock lamp turns on while listening and turns off when sent.
- **Never Cuts Off Mid-Sentence**: Powered by local [`WhisperKit`](https://github.com/argmaxinc/WhisperKit) (Apple Silicon Neural Engine), plus an optional zero-download macOS Built-in Dictation mode.
- **Two-Key Simplicity**:
  - `Caps Lock` → Send immediately
  - `Shift` → Paste for editing (`Shiftで編集`)
- **Works Everywhere**: Antigravity, Cursor, Claude Code, ChatGPT, Slack, Terminal, browsers — any text input on macOS.
- **Privacy First**: Audio never leaves your Mac. Zero accounts, zero telemetry.

## Quick Start

1. Download **`CapsTalk.dmg`** from [GitHub Releases](https://github.com/cocon-app/CapsTalk/releases/latest) (signed & notarized by Apple Developer ID: `cocon Godo Kaisha`).
2. Drag **CapsTalk** into **Applications** and launch it.
3. Grant **Accessibility**, **Input Monitoring**, and **Microphone** permissions in the setup guide.
4. Focus any chat input and press `Caps Lock`!

## Build & Release from Source

```bash
# Build CapsTalk.app
./scripts/build_app.sh
open dist/CapsTalk.app

# Build signed & notarized CapsTalk.dmg
NOTARY_PROFILE="CapsTalkNotary" ./scripts/release_dmg.sh
```

## License

MIT
