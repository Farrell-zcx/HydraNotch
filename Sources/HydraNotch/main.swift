import AppKit
import Foundation
import HydraNotchCore

if CommandLine.arguments.contains("--smoke-test") {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("hydranotch-smoke-\(UUID().uuidString)")
    let persistence = PersistenceService(baseDirectory: tempDir)
    let defaultPos = MainActor.assumeIsolated {
        AppState(persistence: persistence).settings.notchPosition
    }
    let prayers = PrayerCalculator.calculate(for: PrayerCity.presets[0], date: Date())
    let lrc = LyricsParser.parse(lrc: "[00:12.50] Baris satu")
    let qrOK = HydraQRValidator.safeWebURL(from: "https://example.com") != nil
        && HydraQRValidator.safeWebURL(from: "javascript:alert(1)") == nil
    let colorOK = PickedColorInfo(red: 56, green: 189, blue: 248).hex == "#38BDF8"
    let legacyData = #"{"lastOpenedTab":"dictation","accentPreset":"sky","dictationEnabled":true}"#.data(using: .utf8)!
    let migrated = try? JSONDecoder().decode(AppSettings.self, from: legacyData)
    let compatOK = migrated?.lastOpenedTab == .media && migrated?.accentPreset == .sky

    if prayers.count == 6 && lrc.count == 1 && qrOK && colorOK && compatOK && defaultPos == .topCenterNotch {
        try? FileManager.default.removeItem(at: tempDir)
        print("HYDRANOTCH_SMOKE_OK")
        exit(0)
    } else {
        try? FileManager.default.removeItem(at: tempDir)
        fputs("SMOKE_TEST_FAILED\n", stderr)
        exit(1)
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.run()
