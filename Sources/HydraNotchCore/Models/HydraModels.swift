import AppKit
import CoreGraphics
import Foundation

public struct HardwareNotchMetrics: Equatable {
    public let physicalNotchWidth: CGFloat
    public let physicalNotchHeight: CGFloat
    public let wingWidthPoints: CGFloat
    public let hasPhysicalNotch: Bool

    public init(physicalNotchWidth: CGFloat, physicalNotchHeight: CGFloat, wingWidthPoints: CGFloat, hasPhysicalNotch: Bool) {
        self.physicalNotchWidth = physicalNotchWidth
        self.physicalNotchHeight = physicalNotchHeight
        self.wingWidthPoints = wingWidthPoints
        self.hasPhysicalNotch = hasPhysicalNotch
    }

    public var collapsedDockedSize: CGSize {
        if hasPhysicalNotch {
            return CGSize(width: physicalNotchWidth + (wingWidthPoints * 2), height: physicalNotchHeight)
        }
        return CGSize(width: 220, height: 32)
    }

    public static func measure(for screen: NSScreen?, wingWidthCm: Double = 0.5) -> HardwareNotchMetrics {
        let clampedCm = min(max(wingWidthCm, 0.3), 1.2)
        guard let screen = screen else {
            let pts = min(max(round(50.59 * clampedCm), 15), 72)
            return HardwareNotchMetrics(physicalNotchWidth: 179, physicalNotchHeight: 32, wingWidthPoints: pts, hasPhysicalNotch: true)
        }
        let topInset = screen.safeAreaInsets.top
        let leftArea = screen.auxiliaryTopLeftArea ?? .zero
        let rightArea = screen.auxiliaryTopRightArea ?? .zero
        let rawNotchW = screen.frame.width - leftArea.width - rightArea.width
        let hasNotch = topInset > 0 && rawNotchW > 80 && rawNotchW < 400

        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
        let mmSize = CGDisplayScreenSize(displayID)
        let ptsPerCm: CGFloat
        if mmSize.width > 50 {
            ptsPerCm = screen.frame.width / (mmSize.width / 10.0)
        } else {
            ptsPerCm = 50.0
        }
        let wingPts = min(max(round(ptsPerCm * clampedCm), 15), 72)
        return HardwareNotchMetrics(
            physicalNotchWidth: hasNotch ? round(rawNotchW) : 179,
            physicalNotchHeight: hasNotch ? round(topInset) : 32,
            wingWidthPoints: wingPts,
            hasPhysicalNotch: hasNotch
        )
    }
}

public enum NotchPosition: String, CaseIterable, Codable, Identifiable {
    case topCenterNotch
    case topCenterIsland
    case topLeft
    case topRight
    case bottomCenter
    case bottomLeft
    case bottomRight
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .topCenterNotch: return "Top Center (Notch)"
        case .topCenterIsland: return "Top Center (Island)"
        case .topLeft: return "Top Left"
        case .topRight: return "Top Right"
        case .bottomCenter: return "Bottom Center"
        case .bottomLeft: return "Bottom Left"
        case .bottomRight: return "Bottom Right"
        case .custom: return "Custom Drag Position"
        }
    }

    public var isDockedToTopEdge: Bool {
        self == .topCenterNotch
    }

    public func origin(on screenFrame: CGRect, visibleFrame: CGRect, panelSize: CGSize, customNormalized: CGPoint?) -> CGPoint {
        let edgePad: CGFloat = 14
        let topBarY = screenFrame.maxY - panelSize.height
        let islandTopY = visibleFrame.maxY - panelSize.height - 10
        let bottomY = visibleFrame.minY + 14

        switch self {
        case .topCenterNotch:
            return CGPoint(x: screenFrame.midX - panelSize.width / 2, y: topBarY)
        case .topCenterIsland:
            return CGPoint(x: screenFrame.midX - panelSize.width / 2, y: islandTopY)
        case .topLeft:
            return CGPoint(x: visibleFrame.minX + edgePad, y: islandTopY)
        case .topRight:
            return CGPoint(x: visibleFrame.maxX - panelSize.width - edgePad, y: islandTopY)
        case .bottomCenter:
            return CGPoint(x: screenFrame.midX - panelSize.width / 2, y: bottomY)
        case .bottomLeft:
            return CGPoint(x: visibleFrame.minX + edgePad, y: bottomY)
        case .bottomRight:
            return CGPoint(x: visibleFrame.maxX - panelSize.width - edgePad, y: bottomY)
        case .custom:
            if let norm = customNormalized {
                let rawX = screenFrame.minX + norm.x * max(1, screenFrame.width - panelSize.width)
                let rawY = screenFrame.minY + norm.y * max(1, screenFrame.height - panelSize.height)
                let clampedX = min(max(rawX, screenFrame.minX + 8), screenFrame.maxX - panelSize.width - 8)
                let clampedY = min(max(rawY, screenFrame.minY + 8), screenFrame.maxY - panelSize.height)
                return CGPoint(x: clampedX, y: clampedY)
            }
            return CGPoint(x: screenFrame.midX - panelSize.width / 2, y: islandTopY)
        }
    }
}

public enum NotchTab: String, CaseIterable, Codable, Identifiable {
    case media
    case audio
    case focus
    case todo
    case board
    case mirror
    case health
    case monitor

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .media: return "Musik"
        case .audio: return "Audio"
        case .focus: return "Fokus"
        case .todo: return "To-Do"
        case .board: return "Board"
        case .mirror: return "Cermin"
        case .health: return "Jadwal"
        case .monitor: return "Sistem"
        }
    }

    public var symbolName: String {
        switch self {
        case .media: return "music.note"
        case .audio: return "speaker.wave.2"
        case .focus: return "timer"
        case .todo: return "checklist"
        case .board: return "tray.full"
        case .mirror: return "camera.viewfinder"
        case .health: return "moon.stars"
        case .monitor: return "cpu"
        }
    }

    // Only tabs with text input fields may acquire key-window focus when clicked
    public var needsKeyboardInput: Bool {
        switch self {
        case .todo, .board: return true
        case .media, .audio, .focus, .mirror, .health, .monitor: return false
        }
    }

    // Gliese-parity compact width (640pt) with single-row header so vertical height stays sleek
    public var compactExpandedSize: CGSize {
        switch self {
        case .media: return CGSize(width: 640, height: 172)
        case .audio: return CGSize(width: 640, height: 168)
        case .focus: return CGSize(width: 640, height: 168)
        case .todo: return CGSize(width: 640, height: 194)
        case .board: return CGSize(width: 640, height: 196)
        case .mirror: return CGSize(width: 640, height: 186)
        case .health: return CGSize(width: 640, height: 196)
        case .monitor: return CGSize(width: 640, height: 196)
        }
    }
}

public enum AppThemeMode: String, CaseIterable, Codable, Identifiable {
    case dark
    case light

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .dark: return "Gelap"
        case .light: return "Terang"
        }
    }
}

public enum AccentThemePreset: String, CaseIterable, Codable, Identifiable {
    case monochrome
    case system
    case sky
    case indigo
    case jade
    case amber
    case rose

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .monochrome: return "Gliese Mono"
        case .system: return "System macOS"
        case .sky: return "Ocean Sky"
        case .indigo: return "Cobalt Indigo"
        case .jade: return "Emerald Jade"
        case .amber: return "Warm Amber"
        case .rose: return "Coral Rose"
        }
    }
}

public enum NotchSurfaceStyle: String, CaseIterable, Codable, Identifiable {
    case obsidianGlass
    case pureBlack
    case frostedLight

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .obsidianGlass: return "Obsidian Glass"
        case .pureBlack: return "Gliese Black"
        case .frostedLight: return "Frosted Frost"
        }
    }

    public var isDark: Bool {
        self != .frostedLight
    }
}

public enum FullscreenBehavior: String, CaseIterable, Codable, Identifiable {
    case neverHide
    case hideAll
    case hideMediaOnly

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .neverHide: return "Jangan sembunyikan"
        case .hideAll: return "Sembunyikan di semua app"
        case .hideMediaOnly: return "Hanya saat app media fullscreen"
        }
    }
}

public enum MirrorShapeStyle: String, CaseIterable, Codable, Identifiable {
    case rounded
    case circle

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .rounded: return "Rounded"
        case .circle: return "Circle"
        }
    }
}

public enum FocusPhase: String, Codable {
    case focus
    case shortBreak
    case longBreak

    public var label: String {
        switch self {
        case .focus: return "Fokus"
        case .shortBreak: return "Istirahat"
        case .longBreak: return "Istirahat Panjang"
        }
    }
}

public struct TodoItem: Codable, Identifiable, Equatable {
    public var id: UUID
    public var title: String
    public var isDone: Bool
    public var dueHourMinute: String?
    public var createdAt: Date
    public var notifiedTodayKey: String?

    public init(
        id: UUID = UUID(),
        title: String,
        isDone: Bool = false,
        dueHourMinute: String? = nil,
        createdAt: Date = Date(),
        notifiedTodayKey: String? = nil
    ) {
        self.id = id
        self.title = title
        self.isDone = isDone
        self.dueHourMinute = dueHourMinute
        self.createdAt = createdAt
        self.notifiedTodayKey = notifiedTodayKey
    }
}

public enum ClipboardKind: String, Codable {
    case text
    case image
}

public struct ClipboardEntry: Codable, Identifiable, Equatable {
    public var id: UUID
    public var kind: ClipboardKind
    public var textPreview: String
    public var fullText: String?
    public var imageFilename: String?
    public var isPinned: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        kind: ClipboardKind,
        textPreview: String,
        fullText: String? = nil,
        imageFilename: String? = nil,
        isPinned: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.textPreview = textPreview
        self.fullText = fullText
        self.imageFilename = imageFilename
        self.isPinned = isPinned
        self.createdAt = createdAt
    }
}

public struct ShelfFileItem: Codable, Identifiable, Equatable {
    public var id: UUID
    public var path: String
    public var filename: String
    public var byteSize: Int64
    public var addedAt: Date

    public init(id: UUID = UUID(), path: String, filename: String, byteSize: Int64, addedAt: Date = Date()) {
        self.id = id
        self.path = path
        self.filename = filename
        self.byteSize = byteSize
        self.addedAt = addedAt
    }
}

public struct LyricLine: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public let timeSeconds: Double
    public let text: String

    public init(timeSeconds: Double, text: String) {
        self.timeSeconds = timeSeconds
        self.text = text
    }
}

public struct MediaTrackInfo: Equatable, Sendable {
    public var sourceName: String
    public var bundleIdentifier: String
    public var title: String
    public var artist: String
    public var album: String
    public var isPlaying: Bool
    public var positionSeconds: Double
    public var durationSeconds: Double
    public var artworkURL: String?
    public var artworkData: Data?
    public var canSeek: Bool
    public var metadataTimestamp: Date?

    public static let empty = MediaTrackInfo(
        sourceName: "",
        bundleIdentifier: "",
        title: "",
        artist: "",
        album: "",
        isPlaying: false,
        positionSeconds: 0,
        durationSeconds: 0,
        artworkURL: nil,
        artworkData: nil,
        canSeek: false,
        metadataTimestamp: nil
    )

    public init(
        sourceName: String,
        bundleIdentifier: String,
        title: String,
        artist: String,
        album: String,
        isPlaying: Bool,
        positionSeconds: Double,
        durationSeconds: Double,
        artworkURL: String?,
        artworkData: Data?,
        canSeek: Bool,
        metadataTimestamp: Date? = nil
    ) {
        self.sourceName = sourceName
        self.bundleIdentifier = bundleIdentifier
        self.title = title
        self.artist = artist
        self.album = album
        self.isPlaying = isPlaying
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
        self.artworkURL = artworkURL
        self.artworkData = artworkData
        self.canSeek = canSeek
        self.metadataTimestamp = metadataTimestamp
    }
}

public enum PrayerLocationMode: String, CaseIterable, Codable, Identifiable {
    case auto
    case manual

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .auto: return "Otomatis (Lokasi Mac)"
        case .manual: return "Pilih Kota Manual"
        }
    }
}

public struct ResolvedPrayerLocation: Codable, Equatable {
    public var cityName: String
    public var region: String
    public var latitude: Double
    public var longitude: Double
    public var timezoneHours: Double
    public var sourceLabel: String
    public var updatedAt: Date

    public init(
        cityName: String,
        region: String,
        latitude: Double,
        longitude: Double,
        timezoneHours: Double,
        sourceLabel: String,
        updatedAt: Date = Date()
    ) {
        self.cityName = cityName
        self.region = region
        self.latitude = latitude
        self.longitude = longitude
        self.timezoneHours = timezoneHours
        self.sourceLabel = sourceLabel
        self.updatedAt = updatedAt
    }

    public var asPrayerCity: PrayerCity {
        PrayerCity(
            name: cityName,
            province: region,
            latitude: latitude,
            longitude: longitude,
            timezoneHours: timezoneHours
        )
    }
}

public struct PrayerCity: Codable, Identifiable, Equatable, Hashable {
    public var id: String { name }
    public let name: String
    public let province: String
    public let latitude: Double
    public let longitude: Double
    public let timezoneHours: Double

    public static let presets: [PrayerCity] = [
        PrayerCity(name: "Purwokerto", province: "Jawa Tengah", latitude: -7.4243, longitude: 109.2302, timezoneHours: 7),
        PrayerCity(name: "Jakarta", province: "DKI Jakarta", latitude: -6.2088, longitude: 106.8456, timezoneHours: 7),
        PrayerCity(name: "Bandung", province: "Jawa Barat", latitude: -6.9175, longitude: 107.6191, timezoneHours: 7),
        PrayerCity(name: "Semarang", province: "Jawa Tengah", latitude: -6.9667, longitude: 110.4167, timezoneHours: 7),
        PrayerCity(name: "Yogyakarta", province: "DI Yogyakarta", latitude: -7.7956, longitude: 110.3695, timezoneHours: 7),
        PrayerCity(name: "Surabaya", province: "Jawa Timur", latitude: -7.2575, longitude: 112.7521, timezoneHours: 7),
        PrayerCity(name: "Malang", province: "Jawa Timur", latitude: -7.9666, longitude: 112.6326, timezoneHours: 7),
        PrayerCity(name: "Medan", province: "Sumatera Utara", latitude: 3.5952, longitude: 98.6722, timezoneHours: 7),
        PrayerCity(name: "Makassar", province: "Sulawesi Selatan", latitude: -5.1477, longitude: 119.4327, timezoneHours: 8),
        PrayerCity(name: "Denpasar", province: "Bali", latitude: -8.6705, longitude: 115.2126, timezoneHours: 8),
        PrayerCity(name: "Balikpapan", province: "Kalimantan Timur", latitude: -1.2379, longitude: 116.8529, timezoneHours: 8),
        PrayerCity(name: "Jayapura", province: "Papua", latitude: -2.5916, longitude: 140.6690, timezoneHours: 9)
    ]
}

public struct PrayerTimeEntry: Identifiable, Equatable {
    public var id: String { name }
    public let name: String
    public let date: Date
    public let formattedTime: String
}

public struct ScreenTimeEntry: Codable, Identifiable, Equatable {
    public var id: String { bundleIdentifier }
    public let bundleIdentifier: String
    public var appName: String
    public var seconds: Int

    public init(bundleIdentifier: String, appName: String, seconds: Int) {
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.seconds = seconds
    }
}

public struct ShortcutBinding: Codable, Equatable {
    public var keyCode: UInt32
    public var carbonModifiers: UInt32
    public var displayText: String

    public init(keyCode: UInt32, carbonModifiers: UInt32, displayText: String) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.displayText = displayText
    }

    public static let defaultToggleNotch = ShortcutBinding(keyCode: 49, carbonModifiers: 2048, displayText: "Option + Space")
    public static let safeScreenshot = ShortcutBinding(keyCode: 19, carbonModifiers: 4096 | 512, displayText: "Ctrl + Shift + 2")
}

public struct DetectedQRCode: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let payload: String
    public let symbology: String
    public let boundingBox: CGRect
    public let safeWebURL: URL?

    public init(
        id: UUID = UUID(),
        payload: String,
        symbology: String = "QR",
        boundingBox: CGRect = .zero,
        safeWebURL: URL? = nil
    ) {
        self.id = id
        self.payload = payload
        self.symbology = symbology
        self.boundingBox = boundingBox
        self.safeWebURL = safeWebURL
    }
}

public struct PickedColorInfo: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let red: Int
    public let green: Int
    public let blue: Int
    public let hex: String
    public let rgb: String

    public init(id: UUID = UUID(), red: Int, green: Int, blue: Int) {
        let r = min(255, max(0, red))
        let g = min(255, max(0, green))
        let b = min(255, max(0, blue))
        self.id = id
        self.red = r
        self.green = g
        self.blue = b
        self.hex = String(format: "#%02X%02X%02X", r, g, b)
        self.rgb = "rgb(\(r), \(g), \(b))"
    }

    public var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(red) / 255.0, green: CGFloat(green) / 255.0, blue: CGFloat(blue) / 255.0, alpha: 1.0)
    }
}

public enum ThermalLevel: String, Codable, Equatable, Sendable {
    case nominal
    case fair
    case serious
    case critical

    public var label: String {
        switch self {
        case .nominal: return "Normal"
        case .fair: return "Hangat"
        case .serious: return "Panas"
        case .critical: return "Kritis"
        }
    }

    public static func from(_ state: ProcessInfo.ThermalState) -> ThermalLevel {
        switch state {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .nominal
        }
    }
}

public enum MemoryPressureLevel: String, Codable, Equatable, Sendable {
    case normal
    case warn
    case critical

    public var label: String {
        switch self {
        case .normal: return "Normal"
        case .warn: return "Tinggi"
        case .critical: return "Kritis"
        }
    }
}

public struct SystemMetricsSnapshot: Equatable, Sendable {
    public let cpuPercent: Double
    public let memoryUsedGB: Double
    public let memoryTotalGB: Double
    public let memoryPressure: MemoryPressureLevel
    public let thermalLevel: ThermalLevel
    public let batteryTempCelsius: Double?
    public let sampledAt: Date

    public static let empty = SystemMetricsSnapshot(
        cpuPercent: 0,
        memoryUsedGB: 0,
        memoryTotalGB: Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0,
        memoryPressure: .normal,
        thermalLevel: .nominal,
        batteryTempCelsius: nil,
        sampledAt: Date()
    )

    public init(
        cpuPercent: Double,
        memoryUsedGB: Double,
        memoryTotalGB: Double,
        memoryPressure: MemoryPressureLevel,
        thermalLevel: ThermalLevel,
        batteryTempCelsius: Double?,
        sampledAt: Date = Date()
    ) {
        self.cpuPercent = cpuPercent
        self.memoryUsedGB = memoryUsedGB
        self.memoryTotalGB = memoryTotalGB
        self.memoryPressure = memoryPressure
        self.thermalLevel = thermalLevel
        self.batteryTempCelsius = batteryTempCelsius
        self.sampledAt = sampledAt
    }

    public var memoryUsedRatio: Double {
        guard memoryTotalGB > 0 else { return 0 }
        return min(1.0, max(0.0, memoryUsedGB / memoryTotalGB))
    }
}

public enum MonitoredProcessCategory: String, Codable, Equatable, Sendable {
    case agent
    case devServer
    case toolchain

    public var label: String {
        switch self {
        case .agent: return "Agent"
        case .devServer: return "Server"
        case .toolchain: return "Build"
        }
    }
}

public struct MonitoredProcessItem: Identifiable, Equatable, Sendable {
    public var id: pid_t { pid }
    public let pid: pid_t
    public let displayName: String
    public let category: MonitoredProcessCategory
    public let commandSummary: String
    public let memoryMB: Double

    public init(
        pid: pid_t,
        displayName: String,
        category: MonitoredProcessCategory,
        commandSummary: String,
        memoryMB: Double
    ) {
        self.pid = pid
        self.displayName = displayName
        self.category = category
        self.commandSummary = commandSummary
        self.memoryMB = memoryMB
    }
}

public enum TaskLogSeverity: String, Codable, Equatable, Sendable {
    case sizeWarning
    case rapidGrowth
    case critical

    public var label: String {
        switch self {
        case .sizeWarning: return "Ukuran Besar"
        case .rapidGrowth: return "Tumbuh Cepat"
        case .critical: return "Kritis"
        }
    }
}

public struct TaskLogAlertItem: Identifiable, Equatable, Sendable {
    public var id: String { path }
    public let path: String
    public let filename: String
    public let sessionLabel: String
    public let sizeBytes: Int64
    public let growthBytesPer30s: Int64
    public let severity: TaskLogSeverity
    public let modifiedAt: Date

    public init(
        path: String,
        filename: String,
        sessionLabel: String,
        sizeBytes: Int64,
        growthBytesPer30s: Int64,
        severity: TaskLogSeverity,
        modifiedAt: Date
    ) {
        self.path = path
        self.filename = filename
        self.sessionLabel = sessionLabel
        self.sizeBytes = sizeBytes
        self.growthBytesPer30s = growthBytesPer30s
        self.severity = severity
        self.modifiedAt = modifiedAt
    }

    public var sizeMB: Double {
        Double(sizeBytes) / 1_048_576.0
    }

    public var safeTruncateCommand: String {
        let escaped = path.replacingOccurrences(of: "'", with: "'\\''")
        return "truncate -s 0 '\(escaped)'"
    }
}

public struct AudioDeviceItem: Identifiable, Equatable {
    public let id: UInt32
    public let name: String
    public let isInput: Bool

    public var symbolName: String {
        let lower = name.lowercased()
        if lower.contains("airpod") { return "airpodspro" }
        if lower.contains("headphone") || lower.contains("ear") || lower.contains("headset") { return "headphones" }
        if isInput { return "mic" }
        if lower.contains("hdmi") || lower.contains("display") { return "display" }
        return "hifispeaker"
    }
}

public struct ActiveAudioProcess: Identifiable, Equatable, Sendable {
    public let id: pid_t
    public let name: String
    public let bundleIdentifier: String
    public let audioObjectIDs: [UInt32]
    public let isRunningOutput: Bool

    public init(
        id: pid_t,
        name: String,
        bundleIdentifier: String,
        audioObjectIDs: [UInt32] = [],
        isRunningOutput: Bool = true
    ) {
        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.audioObjectIDs = audioObjectIDs
        self.isRunningOutput = isRunningOutput
    }
}

public struct AppMixerChannel: Identifiable, Equatable, Sendable {
    public var id: String { bundleIdentifier }
    public let pid: pid_t
    public let name: String
    public let bundleIdentifier: String
    public let audioObjectIDs: [UInt32]
    public var isRunningOutput: Bool
    public var volume: Double
    public var isMuted: Bool
    public var isTapActive: Bool

    public init(
        pid: pid_t,
        name: String,
        bundleIdentifier: String,
        audioObjectIDs: [UInt32],
        isRunningOutput: Bool,
        volume: Double = 1.0,
        isMuted: Bool = false,
        isTapActive: Bool = false
    ) {
        self.pid = pid
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.audioObjectIDs = audioObjectIDs
        self.isRunningOutput = isRunningOutput
        self.volume = volume
        self.isMuted = isMuted
        self.isTapActive = isTapActive
    }
}

public struct AudioAppVolume: Identifiable, Equatable, Sendable {
    public var id: String { appName }
    public let appName: String
    public var volume: Double
}

public enum HydraMood: Equatable {
    case idle
    case playing
    case focus
    case breakTime
    case alert
}

public struct AppSettings: Codable, Equatable {
    public var notchPosition: NotchPosition = .topCenterNotch
    public var customOriginNormalized: CGPoint? = nil
    public var autoHideFullscreen: Bool = true
    public var fullscreenBehavior: FullscreenBehavior = .hideAll
    public var hoverToExpand: Bool = true
    public var hoverDelaySeconds: Double = 0.16
    public var wingWidthCm: Double = 0.5
    public var hideFromScreenRecording: Bool = false
    public var rememberLastTab: Bool = true
    public var lastOpenedTab: NotchTab = .media
    public var showMenuBarIcon: Bool = true

    public var themeMode: AppThemeMode = .dark
    public var notchSurfaceStyle: NotchSurfaceStyle = .obsidianGlass
    public var accentPreset: AccentThemePreset = .monochrome
    public var enableWindowShadow: Bool = true
    public var mirrorShape: MirrorShapeStyle = .rounded
    public var showMascotWhenIdle: Bool = true

    public var showLyricsInMedia: Bool = false
    public var coloredWaveform: Bool = true
    public var liveEqualizerEnabled: Bool = false

    public var showBatteryInNotch: Bool = true
    public var showBatteryPercentage: Bool = true
    public var showBatteryInClosedWing: Bool = true

    public var hiddenTabRawValues: [String] = []
    public var taskLogGuardEnabled: Bool = true
    public var taskLogWarningMB: Int = 5
    public var taskLogRapidGrowthMBPer30s: Double = 1.0
    public var showMonitorAlertInClosedWing: Bool = true
    public var showBatteryTempInMonitor: Bool = true

    public var removeShelfAfterDrag: Bool = false

    public var focusMinutes: Int = 25
    public var shortBreakMinutes: Int = 5
    public var longBreakMinutes: Int = 15
    public var drinkReminderEnabled: Bool = true
    public var drinkIntervalMinutes: Int = 60
    public var moveReminderEnabled: Bool = true
    public var moveIntervalMinutes: Int = 45
    public var prayerReminderEnabled: Bool = true
    public var prayerLocationMode: PrayerLocationMode = .auto
    public var prayerCityName: String = "Purwokerto"

    public var toggleNotchHotkeyEnabled: Bool = true
    public var toggleNotchHotkey: ShortcutBinding = .defaultToggleNotch
    public var screenshotEnabled: Bool = true
    public var screenshotHotkey: ShortcutBinding = .safeScreenshot

    public init() {}

    public var visibleTabs: [NotchTab] {
        let hidden = Set(hiddenTabRawValues)
        let filtered = NotchTab.allCases.filter { !hidden.contains($0.rawValue) }
        return filtered.isEmpty ? [.media] : filtered
    }

    public func isTabVisible(_ tab: NotchTab) -> Bool {
        visibleTabs.contains(tab)
    }

    public mutating func setTabVisible(_ tab: NotchTab, visible: Bool) {
        var hidden = Set(hiddenTabRawValues)
        if visible {
            hidden.remove(tab.rawValue)
        } else {
            let remaining = NotchTab.allCases.filter { $0 != tab && !hidden.contains($0.rawValue) }
            guard !remaining.isEmpty else { return }
            hidden.insert(tab.rawValue)
        }
        hiddenTabRawValues = NotchTab.allCases.map(\.rawValue).filter { hidden.contains($0) }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        notchPosition = try c.decodeIfPresent(NotchPosition.self, forKey: .notchPosition) ?? d.notchPosition
        customOriginNormalized = try c.decodeIfPresent(CGPoint.self, forKey: .customOriginNormalized) ?? d.customOriginNormalized
        let legacyHide = try c.decodeIfPresent(Bool.self, forKey: .autoHideFullscreen) ?? d.autoHideFullscreen
        autoHideFullscreen = legacyHide
        fullscreenBehavior = try c.decodeIfPresent(FullscreenBehavior.self, forKey: .fullscreenBehavior) ?? (legacyHide ? .hideAll : .neverHide)
        hoverToExpand = try c.decodeIfPresent(Bool.self, forKey: .hoverToExpand) ?? d.hoverToExpand
        hoverDelaySeconds = try c.decodeIfPresent(Double.self, forKey: .hoverDelaySeconds) ?? d.hoverDelaySeconds
        wingWidthCm = try c.decodeIfPresent(Double.self, forKey: .wingWidthCm) ?? d.wingWidthCm
        hideFromScreenRecording = try c.decodeIfPresent(Bool.self, forKey: .hideFromScreenRecording) ?? d.hideFromScreenRecording
        rememberLastTab = try c.decodeIfPresent(Bool.self, forKey: .rememberLastTab) ?? d.rememberLastTab
        // Safe string decode so removed legacy tabs (e.g. "dictation") cleanly fall back to .media without resetting settings
        if let rawTab = try c.decodeIfPresent(String.self, forKey: .lastOpenedTab),
           let parsedTab = NotchTab(rawValue: rawTab) {
            lastOpenedTab = parsedTab
        } else {
            lastOpenedTab = d.lastOpenedTab
        }
        showMenuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? d.showMenuBarIcon

        themeMode = try c.decodeIfPresent(AppThemeMode.self, forKey: .themeMode) ?? d.themeMode
        notchSurfaceStyle = try c.decodeIfPresent(NotchSurfaceStyle.self, forKey: .notchSurfaceStyle) ?? d.notchSurfaceStyle
        accentPreset = try c.decodeIfPresent(AccentThemePreset.self, forKey: .accentPreset) ?? d.accentPreset
        enableWindowShadow = try c.decodeIfPresent(Bool.self, forKey: .enableWindowShadow) ?? d.enableWindowShadow
        mirrorShape = try c.decodeIfPresent(MirrorShapeStyle.self, forKey: .mirrorShape) ?? d.mirrorShape
        showMascotWhenIdle = try c.decodeIfPresent(Bool.self, forKey: .showMascotWhenIdle) ?? d.showMascotWhenIdle

        showLyricsInMedia = try c.decodeIfPresent(Bool.self, forKey: .showLyricsInMedia) ?? d.showLyricsInMedia
        coloredWaveform = try c.decodeIfPresent(Bool.self, forKey: .coloredWaveform) ?? d.coloredWaveform
        liveEqualizerEnabled = try c.decodeIfPresent(Bool.self, forKey: .liveEqualizerEnabled) ?? d.liveEqualizerEnabled

        showBatteryInNotch = try c.decodeIfPresent(Bool.self, forKey: .showBatteryInNotch) ?? d.showBatteryInNotch
        showBatteryPercentage = try c.decodeIfPresent(Bool.self, forKey: .showBatteryPercentage) ?? d.showBatteryPercentage
        showBatteryInClosedWing = try c.decodeIfPresent(Bool.self, forKey: .showBatteryInClosedWing) ?? d.showBatteryInClosedWing

        let rawHidden = try c.decodeIfPresent([String].self, forKey: .hiddenTabRawValues) ?? d.hiddenTabRawValues
        let validHidden = rawHidden.filter { NotchTab(rawValue: $0) != nil }
        if validHidden.count >= NotchTab.allCases.count {
            hiddenTabRawValues = []
        } else {
            hiddenTabRawValues = validHidden
        }
        taskLogGuardEnabled = try c.decodeIfPresent(Bool.self, forKey: .taskLogGuardEnabled) ?? d.taskLogGuardEnabled
        taskLogWarningMB = min(100, max(1, try c.decodeIfPresent(Int.self, forKey: .taskLogWarningMB) ?? d.taskLogWarningMB))
        taskLogRapidGrowthMBPer30s = min(20.0, max(0.25, try c.decodeIfPresent(Double.self, forKey: .taskLogRapidGrowthMBPer30s) ?? d.taskLogRapidGrowthMBPer30s))
        showMonitorAlertInClosedWing = try c.decodeIfPresent(Bool.self, forKey: .showMonitorAlertInClosedWing) ?? d.showMonitorAlertInClosedWing
        showBatteryTempInMonitor = try c.decodeIfPresent(Bool.self, forKey: .showBatteryTempInMonitor) ?? d.showBatteryTempInMonitor

        removeShelfAfterDrag = try c.decodeIfPresent(Bool.self, forKey: .removeShelfAfterDrag) ?? d.removeShelfAfterDrag

        focusMinutes = try c.decodeIfPresent(Int.self, forKey: .focusMinutes) ?? d.focusMinutes
        shortBreakMinutes = try c.decodeIfPresent(Int.self, forKey: .shortBreakMinutes) ?? d.shortBreakMinutes
        longBreakMinutes = try c.decodeIfPresent(Int.self, forKey: .longBreakMinutes) ?? d.longBreakMinutes
        drinkReminderEnabled = try c.decodeIfPresent(Bool.self, forKey: .drinkReminderEnabled) ?? d.drinkReminderEnabled
        drinkIntervalMinutes = try c.decodeIfPresent(Int.self, forKey: .drinkIntervalMinutes) ?? d.drinkIntervalMinutes
        moveReminderEnabled = try c.decodeIfPresent(Bool.self, forKey: .moveReminderEnabled) ?? d.moveReminderEnabled
        moveIntervalMinutes = try c.decodeIfPresent(Int.self, forKey: .moveIntervalMinutes) ?? d.moveIntervalMinutes
        prayerReminderEnabled = try c.decodeIfPresent(Bool.self, forKey: .prayerReminderEnabled) ?? d.prayerReminderEnabled
        prayerLocationMode = try c.decodeIfPresent(PrayerLocationMode.self, forKey: .prayerLocationMode) ?? d.prayerLocationMode
        prayerCityName = try c.decodeIfPresent(String.self, forKey: .prayerCityName) ?? d.prayerCityName

        toggleNotchHotkeyEnabled = try c.decodeIfPresent(Bool.self, forKey: .toggleNotchHotkeyEnabled) ?? d.toggleNotchHotkeyEnabled
        toggleNotchHotkey = try c.decodeIfPresent(ShortcutBinding.self, forKey: .toggleNotchHotkey) ?? d.toggleNotchHotkey
        screenshotEnabled = try c.decodeIfPresent(Bool.self, forKey: .screenshotEnabled) ?? d.screenshotEnabled
        screenshotHotkey = try c.decodeIfPresent(ShortcutBinding.self, forKey: .screenshotHotkey) ?? d.screenshotHotkey
    }
}
