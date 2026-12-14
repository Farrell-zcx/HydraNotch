<p align="center">
  <img src="Resources/hydra-logo-full.png" alt="HydraNotch Logo" width="180" />
</p>

<h1 align="center">HydraNotch</h1>

<p align="center">
  Native macOS SwiftUI + AppKit Dynamic Notch & Companion Workspace built for Apple Silicon Macs (macOS 14.2+).
</p>

---

## Features

- **Hardware-Matched Notch & Single-Row Header:** Dynamically reads the MacBook physical camera cutout (`NSScreen.auxiliaryTopLeftArea` / `auxiliaryTopRightArea`) with live-adjustable bezel wings (`0.3` to `1.2 cm`, default `0.5 cm`) and a compact Gliese-style single-row header (`640 pt` wide).
- **Universal Media & 2-Line Floating Running Lyrics:** Connects automatically to Zen Browser, Brave, Safari, Chrome, Spotify, Apple Music, and other macOS media sources via `media-control`, paired with multi-stage synced LRC lyrics lookup (`LRCLIB` + `lyrics.ovh`). Music tab defaults to a clean full bezel and adds a 1-click Lyrics icon that displays lyrics inside the drawer when hovered and hands off to a click-through 2-line upward-scrolling ticker directly below the camera notch when closed.
- **Non-Stealing Keyboard Focus & Low Power:** Hovering or controlling media/audio never interrupts typing in active apps (`becomesKeyOnlyIfNeeded = true`, cooperative focus restoration on close) with ~`0.0% - 0.6%` idle CPU and ~`18 MB` RAM footprint.
- **Independent Per-App Output Volume Mixer:** Uses native macOS 14.2+ CoreAudio Process Taps (`AudioHardwareCreateProcessTap` + `CATapDescription`) to control output volume and mute per application without changing macOS Master Volume.
- **Dynamic UI Themes:** 7 WCAG AA verified accent presets (`Gliese Mono`, `System macOS`, `Ocean Sky`, `Cobalt Indigo`, `Emerald Jade`, `Warm Amber`, `Coral Rose`) and 3 notch surfaces (`Obsidian Glass`, `Gliese Black`, `Frosted Frost`).
- **Productivity & Utilities:**
  - **Pomodoro Focus Timer** with phase switching and wing countdown indicator
  - **To-Do List** with scheduled notch reminder nudges
  - **Board & File Shelf** (local clipboard history for text/images + drag-and-drop file shelf)
  - **Meeting Camera Mirror** (`Rounded` or `Circle` frame with horizontal flip)
  - **Auto-Location Kemenag Prayer Times** (`CoreLocation` primary, IP geolocation fallback, offline cache/timezone fallback, plus drink/move reminders and local Screen Time)
  - **HydraType** (offline speech dictation with filler cleaner, custom vocabulary, and auto-paste)
  - **HydraShot** (interactive region capture, pen/arrow/text annotations, and Vision OCR)
- **Gliese-Style Settings (8 Categories) & Innovations:**
  - `Hide from Screen Recording` (`NSPanel.sharingType = .none`)
  - Live sliders for bezel wing width (`0.3` to `1.2 cm`) and hover open delay (`0.05` to `0.60 s`)
  - Live `IOKit` Battery Pill in the notch header and optional closed wing charging/low-battery indicator
  - Global hotkeys (`Toggle Notch Open`, `HydraType`, `HydraShot`)

## Requirements

- macOS 14.2 or later (built and tested on Apple Silicon / macOS 26.5)
- Swift 6+ / Xcode Command Line Tools
- Optional (recommended for universal browser & media control):

```zsh
brew install media-control
```

## Build, Test & Run

```zsh
# 1. Debug build & run all 10 test suites
swift build
swift run HydraNotchTestRunner

# 2. Build signed release .app bundle and install to /Applications
bash Scripts/build_app.sh --install

# 3. Verify bundle signature & run smoke test
codesign --verify --deep --strict /Applications/HydraNotch.app
/Applications/HydraNotch.app/Contents/MacOS/HydraNotch --smoke-test

# 4. Launch HydraNotch
open /Applications/HydraNotch.app
```

## macOS Permissions

All personal data (To-Do, Clipboard, Shelf, Screen Time, Settings) is stored locally in `~/Library/Application Support/HydraNotch`. Depending on the modules you use, macOS may prompt for:

- **System Audio Recording:** required for independent per-app output volume mixing (`AudioHardwareCreateProcessTap`)
- **Location Services:** used locally for automatic city detection in offline Kemenag prayer time calculations
- **Camera:** used for the Meeting Mirror tab
- **Microphone & Speech Recognition:** used for HydraType offline dictation
- **Accessibility:** used for auto-paste after dictation

## Project Structure

- `Sources/HydraNotch/` - App entry point & `--smoke-test` hook
- `Sources/HydraNotchCore/` - Models, Services (CoreAudio Process Tap, Media/Lyrics, Battery, Location/Prayer, Focus, Todo, Clipboard/Shelf, HydraType, HydraShot), Theme, and SwiftUI/AppKit Views
- `Sources/HydraNotchTestRunner/` - Standalone test runner covering all core engines
- `Resources/` - Background-removed transparent Hydra logo & emblem assets
- `Scripts/build_app.sh` - Release build, `.icns` icon generation, `Info.plist`, ad-hoc codesign, and `--install` support
