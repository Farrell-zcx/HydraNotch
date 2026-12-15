import AppKit
import Foundation
import HydraNotchCore
import IOKit.ps

func check(_ condition: Bool, _ message: String) {
    if !condition {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

// 1. LyricsParser
let lrc = """
[00:05.20] Baris pertama
[00:12.80] Baris kedua
[00:25.00] Baris ketiga
"""
let lines = LyricsParser.parse(lrc: lrc)
check(lines.count == 3, "LyricsParser count == 3")
check(abs(lines[0].timeSeconds - 5.20) < 0.01, "LyricsParser first timestamp")
check(LyricsParser.activeIndex(in: lines, at: 1.0) == nil, "LyricsParser activeIndex before start")
check(LyricsParser.activeIndex(in: lines, at: 6.0) == 0, "LyricsParser activeIndex line 0")
check(LyricsParser.activeIndex(in: lines, at: 13.0) == 1, "LyricsParser activeIndex line 1")
check(LyricsParser.activeIndex(in: lines, at: 40.0) == 2, "LyricsParser activeIndex line 2")

// 2. DictationFormatter
let vocab = [CustomVocabEntry(spoken: "hidra", replacement: "HydraNotch")]
let formal = DictationFormatter.format(
    raw: "eh hmm halo tim, ini demo hidra sekarang",
    style: .formal,
    removeFillers: true,
    vocabulary: vocab
)
check(formal == "Halo tim, ini demo HydraNotch sekarang.", "DictationFormatter formal: got '\(formal)'")
let casual = DictationFormatter.format(
    raw: "umm test hidra",
    style: .casual,
    removeFillers: true,
    vocabulary: vocab
)
check(casual == "test HydraNotch", "DictationFormatter casual: got '\(casual)'")

// 3. Kemenag Prayer Calculator
let purwokerto = PrayerCity.presets[0]
var comps = DateComponents()
comps.year = 2026
comps.month = 6
comps.day = 15
comps.hour = 12
comps.timeZone = TimeZone(secondsFromGMT: 7 * 3600)
let date = Calendar(identifier: .gregorian).date(from: comps)!
let entries = PrayerCalculator.calculate(for: purwokerto, date: date)
check(entries.count == 6, "PrayerCalculator 6 entries")
check(entries.map(\.name) == ["Subuh", "Terbit", "Dzuhur", "Ashar", "Maghrib", "Isya"], "PrayerCalculator names")
for i in 0..<(entries.count - 1) {
    check(entries[i].date < entries[i + 1].date, "PrayerCalculator chronological \(i)")
}

// 4. Notch 8 Positions & Gliese-Parity Single-Row Compact Sizing
let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
let visible = CGRect(x: 0, y: 0, width: 1470, height: 923)
let size = CGSize(width: 229, height: 32)
let custom = CGPoint(x: 0.25, y: 0.5)
let origins = NotchPosition.allCases.map {
    $0.origin(on: screen, visibleFrame: visible, panelSize: size, customNormalized: custom)
}
check(origins.count == 8, "NotchPosition 8 cases")
check(Set(origins.map { "\(Int($0.x)):\(Int($0.y))" }).count == 8, "NotchPosition 8 distinct origins")
for tab in NotchTab.allCases {
    check(tab.compactExpandedSize.width == 640 && tab.compactExpandedSize.height <= 200, "Gliese-parity compact size for \(tab.title)")
}

// 5. Hardware Notch Metrics (MacBook Air M5 179pt + dynamic wingWidthCm 0.3 to 1.2)
let metricsHalfCm = HardwareNotchMetrics.measure(for: nil, wingWidthCm: 0.5)
check(metricsHalfCm.collapsedDockedSize == CGSize(width: 229, height: 32), "0.5 cm wing gives 229 x 32")
let metricsWideCm = HardwareNotchMetrics.measure(for: nil, wingWidthCm: 1.0)
check(metricsWideCm.collapsedDockedSize == CGSize(width: 281, height: 32), "1.0 cm wing gives 281 x 32")

// 5b. Auto-location IP JSON parser & Jakarta vs Purwokerto prayer delta
let ipJSON = """
{"success":true,"city":"Jakarta","region":"DKI Jakarta","latitude":-6.2088,"longitude":106.8456,"timezone":{"offset":25200}}
""".data(using: .utf8)!
let parsedLoc = LocationService.parseIPWhoIsJSON(ipJSON)
check(parsedLoc?.cityName == "Jakarta" && parsedLoc?.timezoneHours == 7.0, "IP geolocation parser Jakarta")
let jakartaEntries = PrayerCalculator.calculate(for: parsedLoc!.asPrayerCity, date: date)
let pwtDzuhur = entries.first { $0.name == "Dzuhur" }!.date
let jktDzuhur = jakartaEntries.first { $0.name == "Dzuhur" }!.date
let dzuhurDeltaMinutes = jktDzuhur.timeIntervalSince(pwtDzuhur) / 60.0
check(dzuhurDeltaMinutes > 7.0 && dzuhurDeltaMinutes < 12.0, "Jakarta Dzuhur is ~9.5 min later than Purwokerto, got \(dzuhurDeltaMinutes)m")

// 5c. Legacy v1.1 AppSettings JSON backward compatibility & new defaults
let legacyJSON = """
{"focusMinutes":40,"prayerCityName":"Bandung","autoHideFullscreen":false}
""".data(using: .utf8)!
let migrated = try! JSONDecoder().decode(AppSettings.self, from: legacyJSON)
check(migrated.focusMinutes == 40 && migrated.prayerCityName == "Bandung", "Legacy settings fields preserved")
check(migrated.fullscreenBehavior == .neverHide, "Legacy autoHideFullscreen=false maps to .neverHide")
check(migrated.prayerLocationMode == .auto, "Legacy settings default prayerLocationMode to .auto")
check(migrated.accentPreset == .monochrome, "Default accentPreset is Gliese Mono")
check(migrated.wingWidthCm == 0.5 && migrated.hideFromScreenRecording == false && migrated.showBatteryInNotch == true, "New innovation defaults set")

// 5d. BatterySnapshot parser
let battDesc: [String: Any] = [
    kIOPSCurrentCapacityKey as String: 18,
    kIOPSMaxCapacityKey as String: 100,
    kIOPSIsChargingKey as String: false,
    kIOPSPowerSourceStateKey as String: kIOPSBatteryPowerValue as String,
    kIOPSTimeToEmptyKey as String: 95
]
let battSnap = BatterySnapshot.from(description: battDesc, lowPowerMode: true)
check(battSnap.percentage == 18 && battSnap.isLowBattery && battSnap.isLowPowerMode && battSnap.timeRemainingMinutes == 95, "BatterySnapshot low battery parsing")

// 6. Universal Media Control JSON Parser (Zen Browser payload) & Lyrics Sanitizer
let zenJSON = """
{"artist":"Sound Chill","title":"Cup of Joe - Multo (Lyrics)","bundleIdentifier":"app.zen-browser.zen","playing":true,"duration":238.0,"elapsedTimeNow":35.5}
""".data(using: .utf8)!
let parsedMedia = MediaService.parseMediaControlJSON(zenJSON, isStreamWrapper: false)
check(parsedMedia?.sourceName == "Zen Browser", "Zen bundle maps to Zen Browser")
check(parsedMedia?.title == "Cup of Joe - Multo (Lyrics)", "Parsed title matches")
check(parsedMedia?.isPlaying == true, "Parsed playing state")

let ytCands = LyricsQuerySanitizer.buildCandidates(rawTitle: "Cup of Joe - Multo (Lyrics)", rawArtist: "Sound Chill")
check(ytCands.first == LyricsQueryCandidate(artist: "Cup of Joe", track: "Multo"), "YouTube Artist - Title (Lyrics) extracted cleanly: got \(ytCands)")
let billieCands = LyricsQuerySanitizer.buildCandidates(rawTitle: "@Billie Eilish  - WILDFLOWER (Lyrics)", rawArtist: "Dan Music")
check(billieCands.first == LyricsQueryCandidate(artist: "Billie Eilish", track: "WILDFLOWER"), "Strips @ prefix and double spaces cleanly: got \(billieCands)")
let mvCands = LyricsQuerySanitizer.buildCandidates(rawTitle: "NIKI - lowkey (Official Music Video) [4K] | 88rising", rawArtist: "88rising")
check(mvCands.first == LyricsQueryCandidate(artist: "NIKI", track: "lowkey"), "YouTube MV pipe/bracket cleanup: got \(mvCands)")

// Verify Zen-style JSON payload without elapsedTime/duration preserves metadataTimestamp for elapsed calculation
let zenNoElapsedJSON = """
{"artist":"Cup of Joe","title":"Multo - Cup of Joe (Official Lyric Video)","bundleIdentifier":"app.zen-browser.zen","playing":true,"playbackRate":1,"timestamp":"2026-12-14T22:07:51Z"}
""".data(using: .utf8)!
let parsedZenNoElapsed = MediaService.parseMediaControlJSON(zenNoElapsedJSON, isStreamWrapper: false)
check(parsedZenNoElapsed?.metadataTimestamp != nil && parsedZenNoElapsed?.durationSeconds == 0, "Zen payload without elapsed/duration parses metadataTimestamp cleanly")
let mockSearchItems: [[String: Any]] = [
    ["trackName": "Multo", "artistName": "Cup of Joe", "duration": 240.0, "plainLyrics": "plain only"],
    ["trackName": "Multo", "artistName": "Cup of Joe", "duration": 238.0, "syncedLyrics": "[00:10.00] Synced line", "plainLyrics": "Synced line"]
]
let picked = LyricsQuerySanitizer.selectBestLRCLIBItem(from: mockSearchItems, preferredTrack: "Multo", preferredArtist: "Cup of Joe", duration: 238.0)
check((picked?["syncedLyrics"] as? String)?.contains("Synced line") == true, "LRCLIB scorer prefers synced lyrics over plain-only first item")

// 6b. Per-App CoreAudio Gain Curve & Brand Assets
check(ProcessAudioTapEngine.perceptualGain(volume: 0.8, muted: true) == 0.0, "Muted gain == 0")
check(abs(ProcessAudioTapEngine.perceptualGain(volume: 1.0, muted: false) - 1.0) < 0.001, "Full gain == 1.0")
let halfGain = ProcessAudioTapEngine.perceptualGain(volume: 0.5, muted: false)
check(halfGain > 0.30 && halfGain < 0.42, "Perceptual 50% taper: got \(halfGain)")
check(HydraBrandAssets.emblemImage() != nil && HydraBrandAssets.fullLogoImage() != nil, "Transparent Hydra brand assets load cleanly")

// 6c. Keyboard Focus Gating & Below-Notch 2-Line Floating Lyrics Layout
check(NotchTab.todo.needsKeyboardInput && NotchTab.board.needsKeyboardInput && NotchTab.dictation.needsKeyboardInput, "Input tabs allow key focus on demand")
check(!NotchTab.media.needsKeyboardInput && !NotchTab.audio.needsKeyboardInput && !NotchTab.focus.needsKeyboardInput && !NotchTab.mirror.needsKeyboardInput && !NotchTab.health.needsKeyboardInput, "Non-input tabs never steal keyboard focus")

let collapsedLyricsRect = FloatingLyricsLayout.frame(
    screenFrame: screen,
    metrics: metricsHalfCm,
    isMainExpanded: false,
    isMainTopDocked: true,
    mainExpandedSize: NotchTab.media.compactExpandedSize
)
let collapsedNotchBottom = screen.maxY - metricsHalfCm.physicalNotchHeight
check(collapsedLyricsRect.maxY <= collapsedNotchBottom - 6, "Floating lyrics sits strictly below physical notch (maxY=\(collapsedLyricsRect.maxY), notchBottom=\(collapsedNotchBottom))")
check(collapsedLyricsRect.height == 54 && collapsedLyricsRect.width == 400, "Floating lyrics compact 2-line box size")

let expandedLyricsRect = FloatingLyricsLayout.frame(
    screenFrame: screen,
    metrics: metricsHalfCm,
    isMainExpanded: true,
    isMainTopDocked: true,
    mainExpandedSize: NotchTab.media.compactExpandedSize
)
let expandedDrawerBottom = screen.maxY - NotchTab.media.compactExpandedSize.height
check(expandedLyricsRect.maxY <= expandedDrawerBottom - 6, "Expanded floating lyrics shifts cleanly below open drawer")

// 7. Todo Persistence + FocusTimer
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hn-test-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: dir) }
MainActor.assumeIsolated {
    let persistence = PersistenceService(baseDirectory: dir)
    let state = AppState(persistence: persistence)
    check(state.isFloatingLyricsEnabled == false, "Floating lyrics starts hidden until icon toggled")
    state.toggleFloatingLyrics()
    check(state.isFloatingLyricsEnabled == true, "Floating lyrics toggles on")

    let todo = TodoService(persistence: persistence)
    todo.add(title: "Kirim laporan", dueHourMinute: "9:5")
    check(todo.items.count == 1, "Todo added")
    check(todo.items[0].dueHourMinute == "09:05", "Todo normalized HH:mm")

    let reloaded = TodoService(persistence: persistence)
    check(reloaded.items.count == 1 && reloaded.items[0].title == "Kirim laporan", "Todo persistence reload")

    let focus = FocusTimerService(focusMinutes: 1, shortBreakMinutes: 1, longBreakMinutes: 2)
    focus.start()
    focus.remainingSeconds = 1
    focus.stepOneSecond()
    check(focus.completedSessions == 1 && focus.phase == .shortBreak, "FocusTimer phase transition")

    // 8. Shelf Pasteboard, Persistence & Board Drop
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let fileA = dir.appendingPathComponent("alpha.txt")
    let fileB = dir.appendingPathComponent("beta.pdf")
    let missingFile = dir.appendingPathComponent("does-not-exist.txt")
    FileManager.default.createFile(atPath: fileA.path, contents: Data("alpha".utf8))
    FileManager.default.createFile(atPath: fileB.path, contents: Data("beta".utf8))

    let pbURL = NSPasteboard.withUniqueName()
    defer { pbURL.releaseGlobally() }
    pbURL.clearContents()
    let refA = ((fileA as NSURL).fileReferenceURL() as NSURL?) ?? (fileA as NSURL)
    pbURL.writeObjects([refA, fileA as NSURL, missingFile as NSURL])
    check(ShelfPasteboardHelper.hasFileURLs(in: pbURL), "ShelfPasteboardHelper detects file URLs")
    let extractedURLs = ShelfPasteboardHelper.extractFileURLs(from: pbURL)
    check(
        extractedURLs.count == 1 && extractedURLs[0].standardizedFileURL == fileA.standardizedFileURL,
        "ShelfPasteboardHelper resolves file-reference URLs, deduplicates, and filters missing files"
    )

    let pbFilenames = NSPasteboard.withUniqueName()
    defer { pbFilenames.releaseGlobally() }
    pbFilenames.declareTypes([ShelfPasteboardHelper.filenamesPasteboardType], owner: nil)
    pbFilenames.setPropertyList([fileA.path, fileB.path, missingFile.path], forType: ShelfPasteboardHelper.filenamesPasteboardType)
    check(ShelfPasteboardHelper.hasFileURLs(in: pbFilenames), "ShelfPasteboardHelper detects NSFilenamesPboardType")
    let extractedFilenames = ShelfPasteboardHelper.extractFileURLs(from: pbFilenames)
    check(extractedFilenames.count == 2, "ShelfPasteboardHelper extracts NSFilenamesPboardType array")

    let shelf = ClipboardShelfService(persistence: persistence)
    shelf.addShelfURLs([fileA, fileB, fileA])
    check(shelf.shelfFiles.count == 2, "ClipboardShelfService adds unique files")
    let shelfReloaded = ClipboardShelfService(persistence: persistence)
    check(shelfReloaded.shelfFiles.count == 2, "ClipboardShelfService persists shelf files")

    check(
        !state.clipboardShelfService.isDropTargetActive && !state.clipboardShelfService.isDraggingOut,
        "Shelf drag states start inactive"
    )
    state.isExpanded = false
    state.selectedTab = .media
    state.openBoardForDrop()
    check(state.isExpanded && state.selectedTab == .board, "openBoardForDrop opens notch on board tab")
}

print("ALL_SUITES_PASSED (0 failures)")
