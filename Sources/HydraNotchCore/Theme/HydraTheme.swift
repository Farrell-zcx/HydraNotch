import AppKit
import SwiftUI

public enum HydraColors {
    public static let notchHardwareBlack = Color(hex: 0x05070A)
    public static let notchObsidian = Color(hex: 0x0B0E14)
    public static let elevatedSurface = Color(hex: 0x151A23)
    public static let subtleSurface = Color(hex: 0x1E2532)
    public static let hairlineDark = Color(hex: 0x333D4E)

    public static let textPrimaryDark = Color(hex: 0xF8FAFC)
    public static let textSecondaryDark = Color(hex: 0xCBD5E1)

    public static let paperLight = Color(hex: 0xF7F8FA)
    public static let frostLight = Color(hex: 0xE8ECF2)
    public static let cardLight = Color(hex: 0xFFFFFF)
    public static let subtleLight = Color(hex: 0xECEFF4)
    public static let hairlineLight = Color(hex: 0xD1D5DB)
    public static let textPrimaryLight = Color(hex: 0x111827)
    public static let textSecondaryLight = Color(hex: 0x374151)

    // WCAG AA verified palette presets
    public static let monoLight = Color(hex: 0xF8FAFC)
    public static let monoDark = Color(hex: 0x111827)

    public static let skyBright = Color(hex: 0x38BDF8)
    public static let skyTextDark = Color(hex: 0x7DD3FC)
    public static let skyDeep = Color(hex: 0x0369A1)
    public static let skyInk = Color(hex: 0x082F49)

    public static let indigoFillDark = Color(hex: 0x4F46E5)
    public static let indigoTextDark = Color(hex: 0xC7D2FE)
    public static let indigoDeep = Color(hex: 0x4338CA)

    public static let jadeBright = Color(hex: 0x34D399)
    public static let jadeTextDark = Color(hex: 0x6EE7B7)
    public static let jadeDeep = Color(hex: 0x047857)

    public static let amberBright = Color(hex: 0xFBBF24)
    public static let amberTextDark = Color(hex: 0xFDE68A)
    public static let amberDeep = Color(hex: 0xB45309)
    public static let amberInk = Color(hex: 0x1C1917)

    public static let roseFill = Color(hex: 0xBE123C)
    public static let roseTextDark = Color(hex: 0xFDA4AF)

    public static let amberAlert = Color(hex: 0xFBBF24)
    public static let amberDarkText = Color(hex: 0xB45309)
    public static let crimsonAlert = Color(hex: 0xF87171)
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

public extension AccentThemePreset {
    var swatchColor: Color {
        switch self {
        case .monochrome: return Color(hex: 0xE2E8F0)
        case .system: return Color.accentColor
        case .sky: return HydraColors.skyBright
        case .indigo: return HydraColors.indigoFillDark
        case .jade: return HydraColors.jadeBright
        case .amber: return HydraColors.amberBright
        case .rose: return HydraColors.roseFill
        }
    }
}

public struct HydraThemeTokens {
    public let isDark: Bool
    public let isGlassSurface: Bool
    public let accent: AccentThemePreset
    public let surfaceStyle: NotchSurfaceStyle

    public init(
        isDark: Bool,
        isGlassSurface: Bool = false,
        accent: AccentThemePreset = .monochrome,
        surfaceStyle: NotchSurfaceStyle = .obsidianGlass
    ) {
        self.isDark = isDark
        self.isGlassSurface = isGlassSurface
        self.accent = accent
        self.surfaceStyle = surfaceStyle
    }

    public static func forNotch(settings: AppSettings) -> HydraThemeTokens {
        let style = settings.notchSurfaceStyle
        return HydraThemeTokens(
            isDark: style.isDark,
            isGlassSurface: style != .pureBlack,
            accent: settings.accentPreset,
            surfaceStyle: style
        )
    }

    public static func forSettingsWindow(settings: AppSettings) -> HydraThemeTokens {
        let dark = settings.themeMode == .dark
        return HydraThemeTokens(
            isDark: dark,
            isGlassSurface: false,
            accent: settings.accentPreset,
            surfaceStyle: dark ? .obsidianGlass : .frostedLight
        )
    }

    public var background: Color {
        if isGlassSurface {
            return isDark ? HydraColors.notchObsidian.opacity(0.76) : HydraColors.frostLight.opacity(0.84)
        }
        if surfaceStyle == .pureBlack && isDark {
            return HydraColors.notchHardwareBlack
        }
        return isDark ? HydraColors.notchObsidian : HydraColors.paperLight
    }

    public var surface: Color {
        if isGlassSurface {
            return isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
        }
        if surfaceStyle == .pureBlack && isDark {
            return Color.white.opacity(0.07)
        }
        return isDark ? HydraColors.elevatedSurface : HydraColors.cardLight
    }

    public var subtle: Color {
        if isGlassSurface {
            return isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10)
        }
        if surfaceStyle == .pureBlack && isDark {
            return Color.white.opacity(0.12)
        }
        return isDark ? HydraColors.subtleSurface : HydraColors.subtleLight
    }

    public var border: Color {
        if isGlassSurface {
            return isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.14)
        }
        if surfaceStyle == .pureBlack && isDark {
            return Color.white.opacity(0.13)
        }
        return isDark ? HydraColors.hairlineDark : HydraColors.hairlineLight
    }

    public var textPrimary: Color { isDark ? HydraColors.textPrimaryDark : HydraColors.textPrimaryLight }
    public var textSecondary: Color { isDark ? HydraColors.textSecondaryDark : HydraColors.textSecondaryLight }

    public var accentFill: Color {
        switch accent {
        case .monochrome: return isDark ? HydraColors.monoLight : HydraColors.monoDark
        case .system: return Color.accentColor
        case .sky: return isDark ? HydraColors.skyBright : HydraColors.skyDeep
        case .indigo: return isDark ? HydraColors.indigoFillDark : HydraColors.indigoDeep
        case .jade: return isDark ? HydraColors.jadeBright : HydraColors.jadeDeep
        case .amber: return isDark ? HydraColors.amberBright : HydraColors.amberDeep
        case .rose: return HydraColors.roseFill
        }
    }

    public var accentForeground: Color {
        switch accent {
        case .monochrome: return isDark ? HydraColors.notchObsidian : Color.white
        case .system: return Color.white
        case .sky: return isDark ? HydraColors.skyInk : Color.white
        case .indigo: return Color.white
        case .jade: return isDark ? HydraColors.notchObsidian : Color.white
        case .amber: return isDark ? HydraColors.amberInk : Color.white
        case .rose: return Color.white
        }
    }

    public var accentText: Color {
        switch accent {
        case .monochrome: return isDark ? HydraColors.monoLight : HydraColors.monoDark
        case .system: return Color.accentColor
        case .sky: return isDark ? HydraColors.skyTextDark : HydraColors.skyDeep
        case .indigo: return isDark ? HydraColors.indigoTextDark : HydraColors.indigoDeep
        case .jade: return isDark ? HydraColors.jadeTextDark : HydraColors.jadeDeep
        case .amber: return isDark ? HydraColors.amberTextDark : HydraColors.amberDeep
        case .rose: return isDark ? HydraColors.roseTextDark : HydraColors.roseFill
        }
    }

    public var alertText: Color { isDark ? HydraColors.amberAlert : HydraColors.amberDarkText }
}

// Native macOS behind-window frosted glass view used only on outer window shells (R-10 dose cap).
public struct GlassBackdropView: NSViewRepresentable {
    public let material: NSVisualEffectView.Material
    public let blendingMode: NSVisualEffectView.BlendingMode
    public let isDark: Bool

    public init(
        material: NSVisualEffectView.Material = .hudWindow,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        isDark: Bool = true
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.isDark = isDark
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
        nsView.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    }
}

// Gliese-style sleek pill slider without chunky default macOS knob
public struct HydraSleekSlider: View {
    @Binding public var value: Double
    public var range: ClosedRange<Double>
    public var fillColor: Color
    public var trackColor: Color
    public var height: CGFloat
    public var isEnabled: Bool

    @State private var isDragging = false

    public init(
        value: Binding<Double>,
        in range: ClosedRange<Double> = 0...1,
        fillColor: Color,
        trackColor: Color,
        height: CGFloat = 6,
        isEnabled: Bool = true
    ) {
        self._value = value
        self.range = range
        self.fillColor = fillColor
        self.trackColor = trackColor
        self.height = height
        self.isEnabled = isEnabled
    }

    private var normalized: Double {
        let span = max(0.0001, range.upperBound - range.lowerBound)
        return min(1.0, max(0.0, (value - range.lowerBound) / span))
    }

    public var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let activeH = isDragging ? height + 2 : height
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)
                    .frame(height: activeH)
                Capsule()
                    .fill(isEnabled ? fillColor : fillColor.opacity(0.45))
                    .frame(width: max(activeH, w * CGFloat(normalized)), height: activeH)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        guard isEnabled else { return }
                        isDragging = true
                        let ratio = min(1.0, max(0.0, Double(drag.location.x / w)))
                        value = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
        }
        .frame(height: max(16, height + 8))
    }
}

public struct MiniWaveformView: View {
    public let isPlaying: Bool
    public var accentColor: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tick: Int = 0

    public init(isPlaying: Bool, accentColor: Color = HydraColors.monoLight) {
        self.isPlaying = isPlaying
        self.accentColor = accentColor
    }

    public var body: some View {
        // Fixed-frame bars scaled via GPU transform so AppKit never triggers full window relayout
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 1)
                    .fill(isPlaying ? accentColor : HydraColors.textSecondaryDark.opacity(0.55))
                    .frame(width: 2.2, height: 12)
                    .scaleEffect(x: 1.0, y: barScale(index: idx), anchor: .bottom)
            }
        }
        .frame(width: 11, height: 12)
        .task(id: isPlaying) {
            guard isPlaying && !reduceMotion else { return }
            while !Task.isCancelled {
                tick = (tick + 1) % 6
                try? await Task.sleep(nanoseconds: 450_000_000)
            }
        }
    }

    private func barScale(index: Int) -> CGFloat {
        guard isPlaying else { return 0.33 }
        if reduceMotion { return [0.58, 0.92, 0.50][index] }
        let pattern: [[CGFloat]] = [
            [0.42, 0.92, 0.58],
            [0.84, 0.50, 1.00],
            [0.58, 1.00, 0.42],
            [0.92, 0.67, 0.75],
            [0.50, 0.84, 0.92],
            [0.75, 0.42, 0.58]
        ]
        return pattern[tick % pattern.count][index]
    }
}

public struct LiveEqualizerBarsView: View {
    @ObservedObject public var spectrumStore: AudioSpectrumStore
    public let isPlaying: Bool
    public let isLiveEnabled: Bool
    public let barCount: Int
    public var accentColor: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        spectrumStore: AudioSpectrumStore,
        isPlaying: Bool,
        isLiveEnabled: Bool,
        barCount: Int = 3,
        accentColor: Color = HydraColors.monoLight
    ) {
        self.spectrumStore = spectrumStore
        self.isPlaying = isPlaying
        self.isLiveEnabled = isLiveEnabled
        self.barCount = min(5, max(3, barCount))
        self.accentColor = accentColor
    }

    public var body: some View {
        if isLiveEnabled && spectrumStore.isLiveActive && !reduceMotion {
            let count = barCount
            let totalWidth = CGFloat(count) * 2.2 + CGFloat(count - 1) * 1.8
            HStack(spacing: 1.8) {
                ForEach(0..<count, id: \.self) { idx in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(isPlaying ? accentColor : HydraColors.textSecondaryDark.opacity(0.55))
                        .frame(width: 2.2, height: 12)
                        .scaleEffect(x: 1.0, y: bandLevel(for: idx, total: count), anchor: .bottom)
                        .animation(.linear(duration: 0.06), value: spectrumStore.levels)
                }
            }
            .frame(width: totalWidth, height: 12)
        } else {
            MiniWaveformView(isPlaying: isPlaying, accentColor: accentColor)
        }
    }

    private func bandLevel(for index: Int, total: Int) -> CGFloat {
        let levels = spectrumStore.levels
        guard levels.count >= 5 else { return 0.25 }
        if total == 3 {
            switch index {
            case 0: return max(levels[0], levels[1] * 0.85)
            case 1: return levels[2]
            default: return max(levels[3], levels[4])
            }
        }
        return levels[min(index, levels.count - 1)]
    }
}

public enum HydraBrandAssets {
    private static let cachedEmblem: NSImage? = loadTemplatePNG(named: "hydra-emblem")
    private static let cachedFullLogo: NSImage? = loadTemplatePNG(named: "hydra-logo-full")

    private static func loadTemplatePNG(named name: String) -> NSImage? {
        if let url = Bundle.main.url(forResource: name, withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            img.isTemplate = true
            return img
        }
        let cwdPath = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/\(name).png").path
        if let img = NSImage(contentsOfFile: cwdPath) {
            img.isTemplate = true
            return img
        }
        return nil
    }

    public static func emblemImage() -> NSImage? {
        cachedEmblem
    }

    public static func fullLogoImage() -> NSImage? {
        cachedFullLogo
    }
}

public struct HydraMascotView: View {
    public let mood: HydraMood
    public let size: CGFloat
    public var accentColor: Color

    public init(mood: HydraMood, size: CGFloat = 20, accentColor: Color = HydraColors.monoLight) {
        self.mood = mood
        self.size = size
        self.accentColor = accentColor
    }

    public var body: some View {
        let tintColor: Color = (mood == .alert) ? HydraColors.amberAlert : accentColor
        Group {
            if let img = HydraBrandAssets.emblemImage() {
                Image(nsImage: img)
                    .renderingMode(.template)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .foregroundColor(tintColor)
            } else {
                Image(systemName: "flame.fill")
                    .font(.system(size: size * 0.72, weight: .semibold))
                    .foregroundColor(tintColor)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Logo HydraNotch, status \(moodLabel)")
    }

    private var moodLabel: String {
        switch mood {
        case .idle: return "siap"
        case .playing: return "memutar musik"
        case .focus: return "mode fokus"
        case .breakTime: return "istirahat"
        case .alert: return "pengingat aktif"
        }
    }
}
