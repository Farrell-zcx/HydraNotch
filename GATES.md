# HydraNotch Acceptance Gates

## G1: Swift Package Compilation
- Scope: `Package.swift`, `Sources/**`
- CHECK: `swift build`
- EXPECT: `Build complete!`

## G2: Unit Tests for Core Engines (Pomodoro, Prayer Times, Lyrics Parser, Legacy AppSettings Migration, Live EQ DSP/AGC, Standalone Media Parsers, QR Vision + URL Validator, Color Picker HEX/RGB, System/Agent Monitor, TaskLog Watchdog, Persistence, Positions)
- Scope: `Sources/HydraNotchTestRunner/**`
- CHECK: `swift run HydraNotchTestRunner`
- EXPECT: `ALL_SUITES_PASSED (0 failures)`

## G3: App Bundle Packaging, Bridge Dylib & Codesign Verification
- Scope: `Scripts/build_app.sh`, `Scripts/MediaRemoteBridge.m`, `dist/HydraNotch.app`
- CHECK: `bash Scripts/build_app.sh && codesign --verify --deep --strict dist/HydraNotch.app && echo APP_BUNDLE_OK`
- EXPECT: `APP_BUNDLE_OK`

## G4: App Launch Smoke Check and Zero Immediate Crash
- Scope: `dist/HydraNotch.app`
- CHECK: `dist/HydraNotch.app/Contents/MacOS/HydraNotch --smoke-test`
- EXPECT: `HYDRANOTCH_SMOKE_OK`

## G5: Antislop Contrast & Low-Power Idle Verification
- Scope: All hex color pairings in `Sources/HydraNotchCore/Theme/HydraTheme.swift` and live runtime idle footprint
- CHECK: `python3 contrast-check.py "#F8FAFC" "#404347"` and live `ps` / `top -l 2` idle check (~0.0%-0.6% CPU, ~18-24 MB RAM)
- EXPECT: `PASS`
