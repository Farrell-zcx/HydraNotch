import AppKit
import CoreImage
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

// 2. Legacy HydraType AppSettings Backward Compatibility & Modular Tab Visibility
let legacyHydraTypeJSON = """
{
  "accentPreset": "sky",
  "wingWidthCm": 0.4,
  "hideFromScreenRecording": true,
  "focusMinutes": 40,
  "prayerCityName": "Bandung",
  "autoHideFullscreen": false,
  "lastOpenedTab": "dictation",
  "dictationEnabled": true,
  "dictationLanguage": "id-ID",
  "dictationStyle": "formal",
  "removeFillers": true,
  "autoPasteAfterDictation": true,
  "customVocabulary": [{"id":"00000000-0000-0000-0000-000000000001","spoken":"a","replacement":"b"}],
  "dictationHotkey": {"keyCode":9,"carbonModifiers":6144,"displayText":"Ctrl + Option + V"}
}
""".data(using: .utf8)!
let migrated = try! JSONDecoder().decode(AppSettings.self, from: legacyHydraTypeJSON)
check(migrated.lastOpenedTab == .media, "Removed 'dictation' lastOpenedTab safely falls back to .media")
check(migrated.accentPreset == .sky && migrated.wingWidthCm == 0.4 && migrated.hideFromScreenRecording == true, "Existing user settings preserved across HydraType removal")
check(migrated.focusMinutes == 40 && migrated.prayerCityName == "Bandung", "Legacy settings fields preserved")
check(migrated.fullscreenBehavior == .neverHide, "Legacy autoHideFullscreen=false maps to .neverHide")
check(migrated.liveEqualizerEnabled == false, "Live Equalizer defaults to OFF (opt-in)")
check(migrated.taskLogGuardEnabled == true && migrated.taskLogWarningMB == 5, "TaskLogGuard defaults active at 5 MB")

var tabSettings = AppSettings()
check(tabSettings.visibleTabs.count == 8 && tabSettings.visibleTabs.contains(.monitor), "8 tabs including .monitor visible by default")
for tab in NotchTab.allCases where tab != .media {
    tabSettings.setTabVisible(tab, visible: false)
}
check(tabSettings.visibleTabs == [.media], "Can hide 7 of 8 tabs")
tabSettings.setTabVisible(.media, visible: false)
check(tabSettings.visibleTabs == [.media], "Guard prevents hiding the last visible tab")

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

// 5. Hardware Notch Metrics & Auto-location IP JSON parser
let metricsHalfCm = HardwareNotchMetrics.measure(for: nil, wingWidthCm: 0.5)
check(metricsHalfCm.collapsedDockedSize == CGSize(width: 229, height: 32), "0.5 cm wing gives 229 x 32")
let metricsWideCm = HardwareNotchMetrics.measure(for: nil, wingWidthCm: 1.0)
check(metricsWideCm.collapsedDockedSize == CGSize(width: 281, height: 32), "1.0 cm wing gives 281 x 32")

let ipJSON = """
{"success":true,"city":"Jakarta","region":"DKI Jakarta","latitude":-6.2088,"longitude":106.8456,"timezone":{"offset":25200}}
""".data(using: .utf8)!
let parsedLoc = LocationService.parseIPWhoIsJSON(ipJSON)
check(parsedLoc?.cityName == "Jakarta" && parsedLoc?.timezoneHours == 7.0, "IP geolocation parser Jakarta")
let jakartaEntries = PrayerCalculator.calculate(for: parsedLoc!.asPrayerCity, date: date)
let pwtDzuhur = entries.first { $0.name == "Dzuhur" }!.date
let jktDzuhur = jakartaEntries.first { $0.name == "Dzuhur" }!.date
let dzuhurDeltaMinutes = jktDzuhur.timeIntervalSince(pwtDzuhur) / 60.0
check(dzuhurDeltaMinutes > 7.0 && dzuhurDeltaMinutes < 12.0, "Jakarta Dzuhur delta check: \(dzuhurDeltaMinutes)m")

// 5b. BatterySnapshot parser
let battDesc: [String: Any] = [
    kIOPSCurrentCapacityKey as String: 18,
    kIOPSMaxCapacityKey as String: 100,
    kIOPSIsChargingKey as String: false,
    kIOPSPowerSourceStateKey as String: kIOPSBatteryPowerValue as String,
    kIOPSTimeToEmptyKey as String: 95
]
let battSnap = BatterySnapshot.from(description: battDesc, lowPowerMode: true)
check(battSnap.percentage == 18 && battSnap.isLowBattery && battSnap.isLowPowerMode && battSnap.timeRemainingMinutes == 95, "BatterySnapshot low battery parsing")

// 6. Universal Media Parser, Standalone Fallback Parsers & Lyrics Sanitizer
let zenJSON = """
{"artist":"Sound Chill","title":"Cup of Joe - Multo (Lyrics)","bundleIdentifier":"app.zen-browser.zen","playing":true,"duration":238.0,"elapsedTimeNow":35.5}
""".data(using: .utf8)!
let parsedMedia = MediaService.parseMediaControlJSON(zenJSON, isStreamWrapper: false)
check(parsedMedia?.sourceName == "Zen Browser" && parsedMedia?.isPlaying == true, "Zen JSON parses cleanly")

let spRaw = "playing||WILDFLOWER||Billie Eilish||HIT ME HARD AND SOFT||42.5||261000||https://i.scdn.co/image/test"
let spParsed = MediaFallbackProvider.parseAppleScriptTrack(raw: spRaw, sourceName: "Spotify", bundleID: "com.spotify.client", durationIsMs: true)
check(spParsed?.title == "WILDFLOWER" && abs((spParsed?.durationSeconds ?? 0) - 261.0) < 0.01 && spParsed?.canSeek == true, "Standalone Spotify AppleScript parser")

let amRaw = "paused||Hati-Hati di Jalan||Tulus||Manusia||18.2||242.0"
let amParsed = MediaFallbackProvider.parseAppleScriptTrack(raw: amRaw, sourceName: "Apple Music", bundleID: "com.apple.Music", durationIsMs: false)
check(amParsed?.title == "Hati-Hati di Jalan" && amParsed?.isPlaying == false && abs((amParsed?.durationSeconds ?? 0) - 242.0) < 0.01, "Standalone Apple Music AppleScript parser")

let zenWin = MediaFallbackProvider.parseBrowserWindowTitle("(3) Billie Eilish - WILDFLOWER - YouTube - Zen Browser", sourceName: "Zen Browser", bundleID: "app.zen-browser.zen")
check(zenWin?.artist == "Billie Eilish" && zenWin?.title == "WILDFLOWER", "Standalone Zen window-title parser strips prefix and suffixes")
check(MediaFallbackProvider.parseBrowserWindowTitle("New Tab - Zen Browser", sourceName: "Zen Browser", bundleID: "app.zen-browser.zen") == nil, "Generic browser tab title ignored")

let ytCands = LyricsQuerySanitizer.buildCandidates(rawTitle: "Cup of Joe - Multo (Lyrics)", rawArtist: "Sound Chill")
check(ytCands.first == LyricsQueryCandidate(artist: "Cup of Joe", track: "Multo"), "YouTube Artist - Title cleanup")
let billieCands = LyricsQuerySanitizer.buildCandidates(rawTitle: "@Billie Eilish  - WILDFLOWER (Lyrics)", rawArtist: "Dan Music")
check(billieCands.first == LyricsQueryCandidate(artist: "Billie Eilish", track: "WILDFLOWER"), "Strips @ prefix cleanly")

// 6b. Live Equalizer DSP, AGC & Lock-Free Ring Buffer
let specBuffer = RealtimeSpectrumBuffer()
let nFrames = RealtimeSpectrumBuffer.frameCapacity
var sineStereo = [Float](repeating: 0, count: nFrames * 2)
for i in 0..<nFrames {
    let sample = Float(sin(2.0 * Double.pi * 1000.0 * Double(i) / 48_000.0)) * 0.65
    sineStereo[i * 2] = sample
    sineStereo[i * 2 + 1] = sample
}
sineStereo.withUnsafeBufferPointer { ptr in
    specBuffer.pushInterleaved(ptr.baseAddress!, frames: nFrames, channels: 2)
}
var consumed: [Float] = []
check(specBuffer.consume(into: &consumed) && consumed.count == nFrames, "RealtimeSpectrumBuffer push/consume works")
check(!specBuffer.consume(into: &consumed), "RealtimeSpectrumBuffer does not double-consume stale buffer")

let analyzer = AudioSpectrumAnalyzer()
let silenceLevels = analyzer.analyze(samples: [Float](repeating: 0, count: nFrames), sampleRate: 48_000)
check(silenceLevels.count == 5 && silenceLevels.allSatisfy { $0 <= 0.25 }, "Live EQ silence stays near baseline")
let toneLevels = analyzer.analyze(samples: consumed, sampleRate: 48_000)
check(toneLevels.count == 5 && toneLevels[2] > 0.55 && toneLevels.allSatisfy { $0 >= 0.18 && $0 <= 1.0 }, "Live EQ 1kHz tone elevates mid band cleanly: \(toneLevels)")
let decayed = analyzer.decayStep()
check(decayed[2] < toneLevels[2], "Live EQ decayStep attenuates smoothly")

// 6c. Per-App CoreAudio Gain Curve & Brand Assets
check(ProcessAudioTapEngine.perceptualGain(volume: 0.8, muted: true) == 0.0, "Muted gain == 0")
check(abs(ProcessAudioTapEngine.perceptualGain(volume: 1.0, muted: false) - 1.0) < 0.001, "Full gain == 1.0")
check(HydraBrandAssets.emblemImage() != nil && HydraBrandAssets.fullLogoImage() != nil, "Transparent Hydra brand assets load cleanly")

// 6d. Keyboard Focus Gating & Below-Notch 2-Line Floating Lyrics Layout
check(NotchTab.todo.needsKeyboardInput && NotchTab.board.needsKeyboardInput, "Only Todo and Board allow key focus")
check(!NotchTab.media.needsKeyboardInput && !NotchTab.audio.needsKeyboardInput && !NotchTab.focus.needsKeyboardInput && !NotchTab.mirror.needsKeyboardInput && !NotchTab.health.needsKeyboardInput && !NotchTab.monitor.needsKeyboardInput, "Non-input tabs including .monitor never steal keyboard focus")

let collapsedLyricsRect = FloatingLyricsLayout.frame(
    screenFrame: screen,
    metrics: metricsHalfCm,
    isMainExpanded: false,
    isMainTopDocked: true,
    mainExpandedSize: NotchTab.media.compactExpandedSize
)
check(collapsedLyricsRect.maxY <= (screen.maxY - metricsHalfCm.physicalNotchHeight) - 6, "Floating lyrics sits below physical notch")

// 7. HydraShot QR Scanner (VNDetectBarcodesRequest + URL Validator) & Color Picker Formatter
check(HydraQRValidator.safeWebURL(from: "https://hydranotch.dev/docs?a=1") != nil, "Valid HTTPS QR URL accepted")
check(HydraQRValidator.safeWebURL(from: "http://localhost:5173") != nil, "Valid HTTP QR URL accepted")
check(HydraQRValidator.safeWebURL(from: "javascript:alert(1)") == nil, "Unsafe javascript: scheme rejected")
check(HydraQRValidator.safeWebURL(from: "file:///etc/passwd") == nil, "Unsafe file: scheme rejected")
check(HydraQRValidator.safeWebURL(from: "Halo dunia biasa") == nil, "Plain text rejected as URL")

// Generate real synthetic QR image via CoreImage and verify Vision VNDetectBarcodesRequest decodes it
let qrFilter = CIFilter(name: "CIQRCodeGenerator")!
qrFilter.setValue("https://hydranotch.local/verify".data(using: .utf8), forKey: "inputMessage")
qrFilter.setValue("M", forKey: "inputCorrectionLevel")
let scaledQR = qrFilter.outputImage!.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
let ciCtx = CIContext()
let qrCG = ciCtx.createCGImage(scaledQR, from: scaledQR.extent)!
let detectedQRResult = (try? HydraShotService.detectBarcodesSync(in: qrCG)) ?? []
check(detectedQRResult.count == 1 && detectedQRResult[0].payload == "https://hydranotch.local/verify" && detectedQRResult[0].safeWebURL?.host == "hydranotch.local", "Vision VNDetectBarcodesRequest decoded synthetic QR cleanly: \(detectedQRResult)")

let sampleColor = NSColor(srgbRed: 56.0 / 255.0, green: 189.0 / 255.0, blue: 248.0 / 255.0, alpha: 1.0)
let formattedColor = HydraColorFormatter.from(nsColor: sampleColor)
check(formattedColor?.hex == "#38BDF8" && formattedColor?.rgb == "rgb(56, 189, 248)", "HydraColorFormatter HEX/RGB accuracy")

let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let swatchCtx = CGContext(
    data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16 * 4,
    space: srgbSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!
swatchCtx.setFillColor(sampleColor.cgColor)
swatchCtx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
let swatchRep = NSBitmapImageRep(cgImage: swatchCtx.makeImage()!)
let sampledPx = HydraColorFormatter.samplePixel(at: CGPoint(x: 0.5, y: 0.5), in: swatchRep)
check(sampledPx?.hex == "#38BDF8", "HydraColorFormatter.samplePixel matches sRGB bitmap: got \(sampledPx?.hex ?? "nil")")
let loupeGrid = HydraColorFormatter.sampleGrid(around: CGPoint(x: 0.5, y: 0.5), in: swatchRep, radius: 4)
check(loupeGrid.count == 9 && loupeGrid[0].count == 9, "Eyedropper loupe grid is 9x9")

// 8. System & Agent Monitor: CPU/RAM/Process Classifier & TaskLogWatchdog (Non-Locking + No DB Touch)
let cpuPct = CPUTicksSnapshot.usagePercent(
    previous: CPUTicksSnapshot(activeTicks: 100, totalTicks: 1000),
    current: CPUTicksSnapshot(activeTicks: 135, totalTicks: 1100)
)
check(abs(cpuPct - 35.0) < 0.01, "CPUTicksSnapshot delta calculation")
check(SystemAgentMonitorService.readCPUTicks() != nil, "host_processor_info succeeds unprivileged")
let memStats = SystemAgentMonitorService.readMemoryStats()
check(memStats.totalGB > 1.0 && memStats.usedGB > 0.0 && memStats.usedGB <= memStats.totalGB * 1.5, "host_statistics64 memory stats valid: \(memStats)")

check(MonitoredProcessClassifier.classify(execName: "agy", commandLine: "agy chat")?.category == .agent, "Classifier detects agy")
check(MonitoredProcessClassifier.classify(execName: "node", commandLine: "node node_modules/.bin/vite --port 5173")?.displayName == "vite (node)", "Classifier detects vite")
check(MonitoredProcessClassifier.classify(execName: "node", commandLine: "node next-server")?.displayName == "next (node)", "Classifier detects next")
check(MonitoredProcessClassifier.classify(execName: "python3", commandLine: "python3 -m uvicorn app:main")?.displayName == "uvicorn", "Classifier detects uvicorn")
check(MonitoredProcessClassifier.classify(execName: "swift-frontend", commandLine: "swift-frontend -c")?.category == .toolchain, "Classifier detects swift-frontend")
check(MonitoredProcessClassifier.classify(execName: "Safari", commandLine: "Safari") == nil, "Classifier ignores regular GUI apps")

// TaskLogWatchdog test: threshold >= 5 MB, rapid growth >= 1 MB / 30s, ignores .db, zero auto-delete
let watchdogDir = FileManager.default.temporaryDirectory.appendingPathComponent("hn-watchdog-\(UUID().uuidString)")
defer { try? FileManager.default.removeItem(at: watchdogDir) }
let fakeGemini = watchdogDir.appendingPathComponent(".gemini", isDirectory: true)
let fakeOrca = watchdogDir.appendingPathComponent("agy-sessions", isDirectory: true)
let fakeDBDir = fakeGemini.appendingPathComponent("antigravity-cli/conversations", isDirectory: true)
let fakeGeminiTasks = fakeGemini.appendingPathComponent("antigravity-cli/brain/conv-aaaa/.system_generated/tasks", isDirectory: true)
let fakeOrcaTasks = fakeOrca.appendingPathComponent("sess12345678/brain/conv-bbbb/.system_generated/tasks", isDirectory: true)
try! FileManager.default.createDirectory(at: fakeDBDir, withIntermediateDirectories: true)
try! FileManager.default.createDirectory(at: fakeGeminiTasks, withIntermediateDirectories: true)
try! FileManager.default.createDirectory(at: fakeOrcaTasks, withIntermediateDirectories: true)

let dbFile = fakeDBDir.appendingPathComponent("state.db")
let smallLog = fakeOrcaTasks.appendingPathComponent("task-small.log")
let bigLog = fakeOrcaTasks.appendingPathComponent("task-big.log")
let growLog = fakeGeminiTasks.appendingPathComponent("task-grow.log")
let rogueDBInTasks = fakeOrcaTasks.appendingPathComponent("task-rogue.db")

try! Data(count: 6 * 1_048_576).write(to: dbFile)
try! Data(count: 6 * 1_048_576).write(to: rogueDBInTasks)
try! Data(count: 4_096).write(to: smallLog)
try! Data(count: Int(5.5 * 1_048_576)).write(to: bigLog)
try! Data(count: 100_000).write(to: growLog)

let watchdog = TaskLogWatchdog()
let t0 = Date()
let scan1 = watchdog.scan(
    roots: [fakeGemini, fakeOrca],
    warningThresholdBytes: 5 * 1_048_576,
    rapidGrowthThresholdBytes: 1 * 1_048_576,
    now: t0
)
check(scan1.count == 1 && scan1[0].filename == "task-big.log" && scan1[0].severity == .sizeWarning, "Watchdog detects >5MB task log and completely ignores .db files: \(scan1)")
check(scan1[0].safeTruncateCommand.hasPrefix("truncate -s 0 '"), "Watchdog produces safe truncate command")

// Simulate rapid growth (+1.2 MB in 20s -> ~1.8 MB/30s >= 1 MB/30s) while still under 5 MB
try! Data(count: 1_350_000).write(to: growLog)
let scan2 = watchdog.scan(
    roots: [fakeGemini, fakeOrca],
    warningThresholdBytes: 5 * 1_048_576,
    rapidGrowthThresholdBytes: 1 * 1_048_576,
    now: t0.addingTimeInterval(20)
)
check(scan2.count == 2 && scan2.contains(where: { $0.filename == "task-grow.log" && $0.severity == .rapidGrowth }), "Watchdog detects rapid growth before hitting 5 MB")
check(FileManager.default.fileExists(atPath: bigLog.path) && FileManager.default.fileExists(atPath: growLog.path) && FileManager.default.fileExists(atPath: dbFile.path), "Watchdog never auto-deletes files")

// 9. Todo Persistence, FocusTimer, Shelf Pasteboard & Board Drop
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
    check(todo.items.count == 1 && todo.items[0].dueHourMinute == "09:05", "Todo normalized HH:mm")
    let reloaded = TodoService(persistence: persistence)
    check(reloaded.items.count == 1 && reloaded.items[0].title == "Kirim laporan", "Todo persistence reload")

    let focus = FocusTimerService(focusMinutes: 1, shortBreakMinutes: 1, longBreakMinutes: 2)
    focus.start()
    focus.remainingSeconds = 1
    focus.stepOneSecond()
    check(focus.completedSessions == 1 && focus.phase == .shortBreak, "FocusTimer phase transition")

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
    check(extractedURLs.count == 1 && extractedURLs[0].standardizedFileURL == fileA.standardizedFileURL, "ShelfPasteboardHelper resolves & deduplicates")

    let shelf = ClipboardShelfService(persistence: persistence)
    shelf.addShelfURLs([fileA, fileB, fileA])
    check(shelf.shelfFiles.count == 2, "ClipboardShelfService adds unique files")

    state.isExpanded = false
    state.selectedTab = .media
    state.openBoardForDrop()
    check(state.isExpanded && state.selectedTab == .board, "openBoardForDrop opens notch on board tab")
}

print("ALL_SUITES_PASSED (0 failures)")
