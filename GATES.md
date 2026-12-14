# HydraNotch Acceptance Gates

## G1: Swift Package Compilation
- Scope: `Package.swift`, `Sources/HydraNotch/**`
- CHECK: `swift build`
- EXPECT: `Build complete!`

## G2: Unit Tests for Core Engines (Pomodoro, Prayer Times, Lyrics Parser, Filler Cleaner, Persistence, Positions)
- Scope: `Sources/HydraNotchTestRunner/**`
- CHECK: `swift run HydraNotchTestRunner`
- EXPECT: `0 failures`

## G3: App Bundle Packaging and Codesign Verification
- Scope: `Scripts/build_app.sh`, `dist/HydraNotch.app`
- CHECK: `bash Scripts/build_app.sh && codesign --verify --deep --strict dist/HydraNotch.app && echo APP_BUNDLE_OK`
- EXPECT: `APP_BUNDLE_OK`

## G4: App Launch Smoke Check and Zero Immediate Crash
- Scope: `dist/HydraNotch.app`
- CHECK: `dist/HydraNotch.app/Contents/MacOS/HydraNotch --smoke-test`
- EXPECT: `HYDRANOTCH_SMOKE_OK`

## G5: Antislop Contrast Verification
- Scope: All hex color pairings in `Sources/HydraNotchCore/Theme/HydraTheme.swift`
- CHECK: `python3 contrast-check.py "#F8FAFC" "#404347"`
- EXPECT: `PASS`
