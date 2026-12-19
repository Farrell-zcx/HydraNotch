<p align="center">
  <img src="Resources/hydra-logo-full.png" alt="HydraNotch Logo" width="180" />
</p>

<h1 align="center">HydraNotch</h1>

<p align="center">
  Native macOS SwiftUI + AppKit Dynamic Notch & Companion Workspace built for Apple Silicon Macs (macOS 14.2+).
</p>

---

## Features

- **Hardware-Matched Notch & Single-Row Header:** Dynamically reads the MacBook physical camera cutout (`NSScreen.auxiliaryTopLeftArea` / `auxiliaryTopRightArea`) with live-adjustable bezel wings (`0.3` to `1.2 cm`, default `0.5 cm`), modular tab visibility toggles in Settings, and a compact Gliese-style single-row header (`640 pt` wide).
- **Standalone Universal Media, Live Equalizer & 2-Line Floating Running Lyrics:** Works standalone without requiring Homebrew `media-control` using a 3-tier fallback chain (`media-control` if installed -> bundled Perl + `MediaRemote` bridge -> event-driven `NSDistributedNotificationCenter` + AppleScript for Spotify/Apple Music/Safari/Chrome/Brave/Arc + Zen/Firefox window-title heuristic -> CoreAudio active process). Includes multi-stage synced LRC lyrics (`LRCLIB` + `lyrics.ovh`), a click-through 2-line upward-scrolling ticker below the notch, and an opt-in real-time CoreAudio **Live Equalizer** on the notch wings with single-owner tap coordination (zero conflicts with per-app mixer taps and automatic 2.5s pause teardown).
- **Non-Stealing Keyboard Focus & Low Power:** Hovering or controlling media/audio/system monitor never interrupts typing in active apps (`becomesKeyOnlyIfNeeded = true`, cooperative focus restoration on close) with ~`0.0% - 0.6%` idle CPU and ~`18 - 22 MB` RAM footprint.
- **Independent Per-App Output Volume Mixer:** Uses native macOS 14.2+ CoreAudio Process Taps (`AudioHardwareCreateProcessTap` + `CATapDescription`) to control output volume and mute per application without changing macOS Master Volume.
- **Dynamic UI Themes:** 7 WCAG AA verified accent presets (`Gliese Mono`, `System macOS`, `Ocean Sky`, `Cobalt Indigo`, `Emerald Jade`, `Warm Amber`, `Coral Rose`) and 3 notch surfaces (`Obsidian Glass`, `Gliese Black`, `Frosted Frost`).
- **Productivity & Utilities:**
  - **Compact System & Agent Monitor (`Sistem` tab):** Unprivileged Apple Silicon CPU (`host_processor_info`), RAM (`host_statistics64`), thermal state (`ProcessInfo.thermalState` + optional `AppleSmartBattery` temperature), on-demand CLI/dev server detection (`agy`, `node`/`vite`/`next`, `uvicorn`, `swift`, `cargo`, `go` via Darwin `libproc`), and a non-locking `task-*.log` early-warning watchdog for `~/.gemini` and `~/Library/Application Support/orca/agy-sessions` (default 5 MB or >= 1 MB/30s growth, never touching `.db` files, with Finder reveal and safe `truncate -s 0` copy actions).
  - **HydraShot Toolkit:** Interactive region capture, pen/arrow/text annotations, Vision OCR (`VNRecognizeTextRequest`), **QR & Barcode Scanner** (`VNDetectBarcodesRequest` with strict `http`/`https` URL opening), and **Color Picker (HEX/RGB)** with both standalone desktop `NSColorSampler` and an in-editor 9x9 pixel magnifying loupe.
  - **Pomodoro Focus Timer** with phase switching and wing countdown indicator.
  - **To-Do List** with scheduled notch reminder nudges.
  - **Board & File Shelf** (local clipboard history for text/images + native drag-and-drop file shelf).
  - **Meeting Camera Mirror** (`Rounded` or `Circle` frame with horizontal flip).
  - **Auto-Location Kemenag Prayer Times** (`CoreLocation` primary, IP geolocation fallback, offline cache/timezone fallback, plus drink/move reminders and local Screen Time).
- **Gliese-Style Settings (8 Categories) & Innovations:**
  - `Hide from Screen Recording` (`NSPanel.sharingType = .none`)
  - Modular tab visibility toggles (show/hide individual notch tabs)
  - Live sliders for bezel wing width (`0.3` to `1.2 cm`) and hover open delay (`0.05` to `0.60 s`)
  - Live `IOKit` Battery Pill in the notch header and optional closed wing charging/low-battery indicator
  - Global hotkeys (`Toggle Notch Open`, `HydraShot`)

## Requirements

- macOS 14.2 or later (built and tested on Apple Silicon / macOS 26.5)
- Swift 6+ / Xcode Command Line Tools
- Optional (not required; bundled standalone bridge & native fallback included):

```zsh
brew install media-control
```

## Build, Test & Run

```zsh
# 1. Debug build & run all test suites
swift build
swift run HydraNotchTestRunner

# 2. Build signed release .app bundle (including standalone MediaRemote bridge) and install to /Applications
bash Scripts/build_app.sh --install

# 3. Verify bundle signature & run smoke test
codesign --verify --deep --strict /Applications/HydraNotch.app
/Applications/HydraNotch.app/Contents/MacOS/HydraNotch --smoke-test

# 4. Launch HydraNotch
open /Applications/HydraNotch.app
```

## macOS Permissions

All personal data (To-Do, Clipboard, Shelf, Screen Time, Settings) is stored locally in `~/Library/Application Support/HydraNotch`. Depending on the modules you use, macOS may prompt for:

- **System Audio Recording:** required for independent per-app output volume mixing and opt-in Live Equalizer (`AudioHardwareCreateProcessTap`)
- **Screen Recording:** required for HydraShot region capture, Quick QR Scan, and desktop Color Picker (`screencapture` / `NSColorSampler`)
- **Location Services:** used locally for automatic city detection in offline Kemenag prayer time calculations
- **Camera:** used for the Meeting Mirror tab
- **Automation (Apple Events):** used for native Spotify, Apple Music, and browser media fallback

*(Microphone, Speech Recognition, and Accessibility permissions are not required.)*

## Project Structure

- `Sources/HydraNotch/` - App entry point & `--smoke-test` hook
- `Sources/HydraNotchCore/` - Models, Services (CoreAudio Process Tap + Live Equalizer, Standalone Media/Lyrics, Battery, Location/Prayer, Focus, Todo, Clipboard/Shelf, HydraShot QR/OCR/Color Picker, System & Agent Monitor), Theme, and SwiftUI/AppKit Views
- `Sources/HydraNotchTestRunner/` - Standalone test runner covering all core engines
- `Resources/` - Transparent Hydra logo/emblem assets and standalone Perl MediaRemote bridge launcher
- `Scripts/` - `build_app.sh` (release build, dylib bridge compile, `.icns` generation, `Info.plist`, ad-hoc codesign, `--install`) and `MediaRemoteBridge.m`
