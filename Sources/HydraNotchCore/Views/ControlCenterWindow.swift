import AVFoundation
import AppKit
import Carbon
import CoreGraphics
import CoreLocation
import SwiftUI

public enum ControlSection: String, CaseIterable, Identifiable {
    case general = "General"
    case appearance = "Appearance"
    case media = "Media"
    case batteryAudio = "Battery & Audio"
    case focusPrayer = "Fokus & Sholat"
    case shelfBoard = "Shelf & Board"
    case shortcuts = "Shortcuts"
    case aboutPermissions = "Izin & About"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .general: return "gearshape.fill"
        case .appearance: return "paintbrush.fill"
        case .media: return "music.note"
        case .batteryAudio: return "battery.100percent.bolt"
        case .focusPrayer: return "moon.stars.fill"
        case .shelfBoard: return "tray.full.fill"
        case .shortcuts: return "command"
        case .aboutPermissions: return "info.circle.fill"
        }
    }

    public var badgeColor: Color {
        switch self {
        case .general: return Color(hex: 0x64748B)
        case .appearance: return Color(hex: 0x4F46E5)
        case .media: return Color(hex: 0xBE123C)
        case .batteryAudio: return Color(hex: 0x047857)
        case .focusPrayer: return Color(hex: 0xB45309)
        case .shelfBoard: return Color(hex: 0x0369A1)
        case .shortcuts: return Color(hex: 0x334155)
        case .aboutPermissions: return Color(hex: 0x475569)
        }
    }
}

@MainActor
public final class ControlCenterWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let appState: AppState

    public init(appState: AppState) {
        self.appState = appState
        super.init()
    }

    public func show() {
        appState.captureExternalAppSnapshot()
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "HydraNotch Settings"
        win.minSize = NSSize(width: 680, height: 460)
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentView = NSHostingView(rootView: ControlCenterView(appState: appState))
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = win
    }

    public func windowWillClose(_ notification: Notification) {
        appState.restoreExternalFocus()
    }
}

public struct ControlCenterView: View {
    @ObservedObject public var appState: AppState
    @State private var selectedSection: ControlSection = .general
    @State private var recordingTarget: ShortcutTarget?
    @State private var showResetConfirm = false

    private enum ShortcutTarget {
        case toggleNotch
        case screenshot
    }

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        let tokens = HydraThemeTokens.forSettingsWindow(settings: appState.settings)
        let isDark = tokens.isDark

        HStack(spacing: 0) {
            // Gliese-style native macOS translucent sidebar with SF Symbol icon badges
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 9) {
                    HydraMascotView(mood: appState.currentMood, size: 24, accentColor: tokens.accentFill)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("HydraNotch")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(tokens.textPrimary)
                        Text("Settings")
                            .font(.system(size: 10))
                            .foregroundColor(tokens.textSecondary)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 10)

                ForEach(ControlSection.allCases) { sec in
                    let active = selectedSection == sec
                    Button {
                        selectedSection = sec
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: sec.symbolName)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 21, height: 21)
                                .background(sec.badgeColor)
                                .cornerRadius(5.5)

                            Text(sec.rawValue)
                                .font(.system(size: 12, weight: active ? .semibold : .regular))
                                .foregroundColor(active ? tokens.accentForeground : tokens.textPrimary)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(active ? tokens.accentFill : Color.clear)
                        .cornerRadius(7)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Button {
                    appState.setExpanded(!appState.isExpanded, pin: !appState.isExpanded)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: appState.isExpanded ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                            .font(.system(size: 11))
                        Text(appState.isExpanded ? "Tutup Notch" : "Buka Notch")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(tokens.subtle)
                    .foregroundColor(tokens.textPrimary)
                    .cornerRadius(7)
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .frame(width: 206)
            .background(
                ZStack {
                    GlassBackdropView(material: .sidebar, blendingMode: .behindWindow, isDark: isDark)
                    tokens.surface.opacity(isDark ? 0.55 : 0.72)
                }
            )

            Divider().background(tokens.border)

            // Active detail pane
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch selectedSection {
                    case .general:
                        generalPane(tokens: tokens)
                    case .appearance:
                        appearancePane(tokens: tokens)
                    case .media:
                        mediaPane(tokens: tokens)
                    case .batteryAudio:
                        batteryAudioPane(tokens: tokens)
                    case .focusPrayer:
                        focusPrayerPane(tokens: tokens)
                    case .shelfBoard:
                        shelfBoardPane(tokens: tokens)
                    case .shortcuts:
                        shortcutsPane(tokens: tokens)
                    case .aboutPermissions:
                        aboutPermissionsPane(tokens: tokens)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(tokens.background)
        }
        .preferredColorScheme(isDark ? .dark : .light)
    }

    // MARK: - 1. General (Gliese Parity + Innovations #1 & #2)

    @ViewBuilder
    private func generalPane(tokens: HydraThemeTokens) -> some View {
        sectionHeader("General", subtitle: "Perilaku jendela notch, ukuran bezel sayap, dan privasi layar.", tokens: tokens)

        settingsCard(title: "Perilaku Notch & Hover", tokens: tokens) {
            Toggle("Buka notch saat kursor diarahkan (Open notch on hover)", isOn: $appState.settings.hoverToExpand)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Hover Delay")
                        .font(.system(size: 12))
                        .foregroundColor(tokens.textPrimary)
                    Spacer()
                    Text(String(format: "%.2f dtk", appState.settings.hoverDelaySeconds))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundColor(tokens.accentText)
                }
                HydraSleekSlider(
                    value: $appState.settings.hoverDelaySeconds,
                    in: 0.05...0.60,
                    fillColor: tokens.accentFill,
                    trackColor: tokens.subtle,
                    height: 6,
                    isEnabled: appState.settings.hoverToExpand
                )
            }

            Divider().background(tokens.border)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Lebar Sayap Bezel (kanan & kiri poni)")
                        .font(.system(size: 12))
                        .foregroundColor(tokens.textPrimary)
                    Spacer()
                    Text(String(format: "%.1f cm (%d pt)", appState.settings.wingWidthCm, Int(appState.hardwareMetrics.wingWidthPoints)))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundColor(tokens.accentText)
                }
                HydraSleekSlider(
                    value: Binding(
                        get: { appState.settings.wingWidthCm },
                        set: { appState.settings.wingWidthCm = (round($0 * 20) / 20) }
                    ),
                    in: 0.3...1.2,
                    fillColor: tokens.accentFill,
                    trackColor: tokens.subtle,
                    height: 6
                )
                Text("Total lebar tertutup saat ini: \(Int(appState.hardwareMetrics.collapsedDockedSize.width)) x \(Int(appState.hardwareMetrics.collapsedDockedSize.height)) pt.")
                    .font(.system(size: 10.5))
                    .foregroundColor(tokens.textSecondary)
            }

            Divider().background(tokens.border)

            Toggle("Ingat tab terakhir saat notch dibuka (Remember last tab)", isOn: $appState.settings.rememberLastTab)
            Toggle("Tampilkan ikon di Menu Bar", isOn: $appState.settings.showMenuBarIcon)
        }

        settingsCard(title: "Privasi & Fullscreen", tokens: tokens) {
            Toggle(isOn: $appState.settings.hideFromScreenRecording) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Hide from Screen Recording")
                        .font(.system(size: 12, weight: .medium))
                    Text("Menyembunyikan notch secara otomatis dari Zoom, Meet, QuickTime, dan tangkapan layar.")
                        .font(.system(size: 10.5))
                        .foregroundColor(tokens.textSecondary)
                }
            }

            Divider().background(tokens.border)

            Picker("Perilaku saat Fullscreen", selection: $appState.settings.fullscreenBehavior) {
                ForEach(FullscreenBehavior.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
        }

        settingsCard(title: "Tab Notch yang Ditampilkan (Modular Tabs)", tokens: tokens) {
            Text("Sembunyikan tab yang jarang dipakai agar header notch lebih lega. Minimal 1 tab harus aktif.")
                .font(.system(size: 10.5))
                .foregroundColor(tokens.textSecondary)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(NotchTab.allCases) { tab in
                    let isShown = appState.settings.isTabVisible(tab)
                    let isLastVisible = isShown && appState.settings.visibleTabs.count <= 1
                    Toggle(isOn: Binding(
                        get: { appState.settings.isTabVisible(tab) },
                        set: { appState.settings.setTabVisible(tab, visible: $0) }
                    )) {
                        HStack(spacing: 5) {
                            Image(systemName: tab.symbolName)
                                .font(.system(size: 10.5))
                                .foregroundColor(tokens.accentText)
                                .frame(width: 16)
                            Text(tab.title)
                                .font(.system(size: 11.5))
                        }
                    }
                    .disabled(isLastVisible)
                }
            }
        }

        settingsCard(title: "Posisi Notch (8 Preset + Custom Drag)", tokens: tokens) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                ForEach(NotchPosition.allCases) { pos in
                    let active = appState.settings.notchPosition == pos
                    Button {
                        appState.settings.notchPosition = pos
                    } label: {
                        Text(pos.displayName)
                            .font(.system(size: 11, weight: active ? .semibold : .regular))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(active ? tokens.accentFill : tokens.subtle.opacity(0.6))
                            .foregroundColor(active ? tokens.accentForeground : tokens.textPrimary)
                            .cornerRadius(7)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - 2. Appearance (Dynamic Accent Presets + Surface Styles)

    @ViewBuilder
    private func appearancePane(tokens: HydraThemeTokens) -> some View {
        sectionHeader("Appearance", subtitle: "Ubah warna aksen UI, gaya permukaan notch, dan bentuk cermin.", tokens: tokens)

        settingsCard(title: "Warna Aksen UI (Color Presets)", tokens: tokens) {
            Text("Berlaku langsung untuk tab aktif, slider audio, scrubber musik, progress fokus, dan tombol utama.")
                .font(.system(size: 11))
                .foregroundColor(tokens.textSecondary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 122), spacing: 8)], spacing: 8) {
                ForEach(AccentThemePreset.allCases) { preset in
                    let active = appState.settings.accentPreset == preset
                    Button {
                        appState.settings.accentPreset = preset
                    } label: {
                        HStack(spacing: 8) {
                            ZStack {
                                Circle()
                                    .fill(preset.swatchColor)
                                    .frame(width: 18, height: 18)
                                    .overlay(Circle().stroke(tokens.border, lineWidth: 1))
                                if active {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundColor(preset == .monochrome || preset == .amber || preset == .sky || preset == .jade ? HydraColors.notchObsidian : .white)
                                }
                            }
                            Text(preset.label)
                                .font(.system(size: 11, weight: active ? .semibold : .regular))
                                .foregroundColor(tokens.textPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(active ? tokens.subtle : tokens.background.opacity(0.45))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(active ? tokens.accentText : tokens.border, lineWidth: active ? 1.5 : 1)
                        )
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        settingsCard(title: "Gaya Permukaan & Tema Jendela", tokens: tokens) {
            HStack {
                Text("Permukaan Notch")
                    .font(.system(size: 12))
                Spacer()
                Picker("", selection: $appState.settings.notchSurfaceStyle) {
                    ForEach(NotchSurfaceStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 310)
            }

            Divider().background(tokens.border)

            HStack {
                Text("Tema Jendela Settings")
                    .font(.system(size: 12))
                Spacer()
                Picker("", selection: $appState.settings.themeMode) {
                    ForEach(AppThemeMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 190)
            }

            Divider().background(tokens.border)

            HStack {
                Text("Bentuk Cermin Kamera")
                    .font(.system(size: 12))
                Spacer()
                Picker("", selection: $appState.settings.mirrorShape) {
                    ForEach(MirrorShapeStyle.allCases) { s in
                        Text(s.label).tag(s)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 190)
            }

            Divider().background(tokens.border)

            Toggle("Aktifkan bayangan jendela (Enable window shadow)", isOn: $appState.settings.enableWindowShadow)
            Toggle("Tampilkan maskot Hydra di sayap kiri saat idle", isOn: $appState.settings.showMascotWhenIdle)
        }
    }

    // MARK: - 3. Media

    @ViewBuilder
    private func mediaPane(tokens: HydraThemeTokens) -> some View {
        sectionHeader("Media", subtitle: "Pengaturan pemutar musik universal (Zen, Brave, Safari, Spotify, Apple Music).", tokens: tokens)

        settingsCard(title: "Tampilan Pemutar, Equalizer & Lirik", tokens: tokens) {
            Toggle("Live Equalizer pada sayap notch (CoreAudio Process Tap)", isOn: $appState.settings.liveEqualizerEnabled)
            Text("Opt-in: membaca spektrum audio real-time saat media diputar (otomatis nonaktif saat jeda, memakai izin System Audio Recording yang sama dengan Audio Mixer).")
                .font(.system(size: 10.5))
                .foregroundColor(tokens.textSecondary)

            Divider().background(tokens.border)

            Toggle("Tampilkan lirik berjalan (di kanan Musik & bawah poni saat tertutup)", isOn: $appState.isFloatingLyricsEnabled)
            Toggle("Warnai waveform sesuai warna aksen UI", isOn: $appState.settings.coloredWaveform)
            Text("Kamu juga bisa menyalakan atau mematikan lirik cepat lewat tombol ikon lirik langsung di tab Musik.")
                .font(.system(size: 10.5))
                .foregroundColor(tokens.textSecondary)
        }

        settingsCard(title: "Status Media Saat Ini", tokens: tokens) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(appState.mediaService.track.title.isEmpty ? "Tidak ada media aktif" : appState.mediaService.track.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(tokens.textPrimary)
                    Text(appState.mediaService.track.title.isEmpty
                         ? "Putar lagu atau video di browser / Spotify / Apple Music untuk terhubung otomatis."
                         : "\(appState.mediaService.track.artist) (\(appState.mediaService.track.sourceName))")
                        .font(.system(size: 11))
                        .foregroundColor(tokens.textSecondary)
                    Text("Backend aktif: \(appState.mediaService.activeBackend.rawValue)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(tokens.accentText)
                }
                Spacer()
                Button("Segarkan") {
                    appState.mediaService.refreshNow()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    // MARK: - 4. Battery & Audio (Innovation #3)

    @ViewBuilder
    private func batteryAudioPane(tokens: HydraThemeTokens) -> some View {
        sectionHeader("Battery & Audio", subtitle: "Indikator baterai langsung di notch dan status perangkat audio macOS.", tokens: tokens)

        let batt = appState.batteryService.snapshot
        settingsCard(title: "Live Battery Pill di Notch", tokens: tokens) {
            HStack(spacing: 12) {
                Image(systemName: batt.symbolName)
                    .font(.system(size: 24))
                    .foregroundColor(batt.isCharging ? HydraColors.jadeBright : (batt.isLowBattery ? HydraColors.amberAlert : tokens.accentText))
                VStack(alignment: .leading, spacing: 2) {
                    Text(batt.hasBattery ? "\(batt.percentage)% - \(batt.statusText)" : "Adaptor Daya Terhubung")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(tokens.textPrimary)
                    if let mins = batt.timeRemainingMinutes {
                        let h = mins / 60
                        let m = mins % 60
                        Text(batt.isCharging ? "Perkiraan penuh: \(h)j \(m)m" : "Perkiraan tersisa: \(h)j \(m)m")
                            .font(.system(size: 11))
                            .foregroundColor(tokens.textSecondary)
                    } else {
                        Text(batt.isLowPowerMode ? "Mode Daya Rendah aktif" : "Dipantau real-time melalui IOKit")
                            .font(.system(size: 11))
                            .foregroundColor(tokens.textSecondary)
                    }
                }
                Spacer()
                Button("Perbarui") {
                    appState.batteryService.refresh()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(10)
            .background(tokens.subtle.opacity(0.6))
            .cornerRadius(8)

            Toggle("Tampilkan Live Battery Pill di header notch", isOn: $appState.settings.showBatteryInNotch)
            Toggle("Tampilkan angka persentase baterai", isOn: $appState.settings.showBatteryPercentage)
                .disabled(!appState.settings.showBatteryInNotch && !appState.settings.showBatteryInClosedWing)
            Toggle("Tampilkan status baterai di sayap tertutup saat mengisi atau daya rendah (<=20%)", isOn: $appState.settings.showBatteryInClosedWing)
        }

        settingsCard(title: "Perangkat Audio Aktif", tokens: tokens) {
            let outName = appState.audioMixerService.outputDevices.first { $0.id == appState.audioMixerService.selectedOutputDeviceID }?.name ?? "Default"
            let inName = appState.audioMixerService.inputDevices.first { $0.id == appState.audioMixerService.selectedInputDeviceID }?.name ?? "Default"
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Output: \(outName) (\(Int(round(appState.audioMixerService.masterVolume * 100)))%)")
                        .font(.system(size: 11.5))
                    Text("Input: \(inName) (\(Int(round(appState.audioMixerService.inputVolume * 100)))%)")
                        .font(.system(size: 11.5))
                        .foregroundColor(tokens.textSecondary)
                }
                Spacer()
                Button("Segarkan Audio") {
                    appState.audioMixerService.refresh()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }

        settingsCard(title: "Monitor Sistem & Guard task-*.log", tokens: tokens) {
            Toggle("Aktifkan peringatan dini task-*.log (.gemini & orca)", isOn: $appState.settings.taskLogGuardEnabled)
            if appState.settings.taskLogGuardEnabled {
                Picker("Ambang batas ukuran log", selection: $appState.settings.taskLogWarningMB) {
                    Text("2 MB").tag(2)
                    Text("5 MB (Default)").tag(5)
                    Text("10 MB").tag(10)
                    Text("25 MB").tag(25)
                }
                Toggle("Tampilkan ikon peringatan di sayap tertutup saat log melampaui batas", isOn: $appState.settings.showMonitorAlertInClosedWing)
            }
            Toggle("Tampilkan suhu baterai/chassis AppleSmartBattery (°C) jika tersedia", isOn: $appState.settings.showBatteryTempInMonitor)
            Text("Guard hanya membaca ukuran file task-*.log tiap 30 detik tanpa membuka/mengunci file .db dan tidak menghapus file secara otomatis.")
                .font(.system(size: 10.5))
                .foregroundColor(tokens.textSecondary)
        }
    }

    // MARK: - 5. Focus & Sholat

    @ViewBuilder
    private func focusPrayerPane(tokens: HydraThemeTokens) -> some View {
        sectionHeader("Fokus & Sholat", subtitle: "Timer Pomodoro, pengingat minum/gerak, dan jadwal sholat Kemenag otomatis.", tokens: tokens)

        settingsCard(title: "Durasi Pomodoro", tokens: tokens) {
            Stepper("Durasi Fokus: \(appState.settings.focusMinutes) menit", value: $appState.settings.focusMinutes, in: 5...90, step: 5)
            Stepper("Istirahat Pendek: \(appState.settings.shortBreakMinutes) menit", value: $appState.settings.shortBreakMinutes, in: 1...30)
            Stepper("Istirahat Panjang: \(appState.settings.longBreakMinutes) menit", value: $appState.settings.longBreakMinutes, in: 5...60, step: 5)
        }

        settingsCard(title: "Pengingat Kesehatan & Jadwal Sholat", tokens: tokens) {
            Toggle("Pengingat minum air", isOn: $appState.settings.drinkReminderEnabled)
            if appState.settings.drinkReminderEnabled {
                Stepper("Interval minum: tiap \(appState.settings.drinkIntervalMinutes) menit", value: $appState.settings.drinkIntervalMinutes, in: 15...180, step: 15)
            }
            Toggle("Pengingat gerak duduk", isOn: $appState.settings.moveReminderEnabled)
            if appState.settings.moveReminderEnabled {
                Stepper("Interval gerak: tiap \(appState.settings.moveIntervalMinutes) menit", value: $appState.settings.moveIntervalMinutes, in: 15...180, step: 15)
            }

            Divider().background(tokens.border)

            Toggle("Pengingat waktu sholat (Kemenag offline)", isOn: $appState.settings.prayerReminderEnabled)
            Picker("Mode Lokasi Sholat", selection: $appState.settings.prayerLocationMode) {
                ForEach(PrayerLocationMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            if appState.settings.prayerLocationMode == .auto {
                HStack {
                    Text(appState.healthService.locationService.isDetecting
                         ? "Mendeteksi lokasi Mac..."
                         : "Terdeteksi: \(appState.healthService.activeCityLabel) (\(appState.healthService.activeLocationSource))")
                        .font(.system(size: 11))
                        .foregroundColor(tokens.textSecondary)
                    Spacer()
                    Button(appState.healthService.locationService.isDetecting ? "Mendeteksi..." : "Perbarui Lokasi") {
                        appState.healthService.refreshLocationNow()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(appState.healthService.locationService.isDetecting)
                }
            } else {
                Picker("Kota Jadwal Sholat", selection: $appState.settings.prayerCityName) {
                    ForEach(PrayerCity.presets) { city in
                        Text("\(city.name) (\(city.province))").tag(city.name)
                    }
                }
            }
        }
    }

    // MARK: - 6. Shelf & Board

    @ViewBuilder
    private func shelfBoardPane(tokens: HydraThemeTokens) -> some View {
        sectionHeader("Shelf & Board", subtitle: "Pengaturan File Shelf (drag & drop) serta riwayat Clipboard lokal.", tokens: tokens)

        settingsCard(title: "Perilaku File Shelf", tokens: tokens) {
            Toggle("Hapus file dari Shelf setelah di-drag keluar", isOn: $appState.settings.removeShelfAfterDrag)

            Divider().background(tokens.border)

            HStack {
                Text("File tersimpan di Shelf: \(appState.clipboardShelfService.shelfFiles.count) item")
                    .font(.system(size: 11.5))
                    .foregroundColor(tokens.textSecondary)
                Spacer()
                Button("Kosongkan Shelf") {
                    appState.clipboardShelfService.clearShelfFiles()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(appState.clipboardShelfService.shelfFiles.isEmpty)
            }
        }

        settingsCard(title: "Riwayat Clipboard (Board)", tokens: tokens) {
            HStack {
                Text("Entri tersimpan: \(appState.clipboardShelfService.clipboardItems.count) item")
                    .font(.system(size: 11.5))
                    .foregroundColor(tokens.textSecondary)
                Spacer()
                Button("Bersihkan Item Tidak Di-pin") {
                    appState.clipboardShelfService.clearUnpinnedClipboard()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(appState.clipboardShelfService.clipboardItems.allSatisfy { $0.isPinned })
            }
        }
    }

    // MARK: - 7. Shortcuts

    @ViewBuilder
    private func shortcutsPane(tokens: HydraThemeTokens) -> some View {
        sectionHeader("Shortcuts", subtitle: "Pintasan keyboard global untuk buka notch dan HydraShot.", tokens: tokens)

        settingsCard(title: "Pintasan Keyboard Global", tokens: tokens) {
            shortcutRow(
                title: "Toggle Notch Open",
                subtitle: "Buka atau tutup drawer notch dari aplikasi mana saja.",
                enabled: $appState.settings.toggleNotchHotkeyEnabled,
                binding: $appState.settings.toggleNotchHotkey,
                target: .toggleNotch,
                tokens: tokens
            )

            Divider().background(tokens.border)

            shortcutRow(
                title: "HydraShot (Screenshot, OCR, QR, Warna)",
                subtitle: "Pilih area layar untuk dibuka di editor anotasi, OCR, QR Scanner, dan Eyedropper.",
                enabled: $appState.settings.screenshotEnabled,
                binding: $appState.settings.screenshotHotkey,
                target: .screenshot,
                tokens: tokens
            )

            HStack(spacing: 8) {
                Spacer()
                Button("Scan QR Cepat") {
                    appState.hydraShotService.captureQuickQR()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Color Picker") {
                    appState.colorPickerService.pickScreenColor()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    appState.hydraShotService.captureInteractiveRegion()
                } label: {
                    Text("Ambil Screenshot")
                        .font(.system(size: 11.5, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(tokens.accentFill)
                        .foregroundColor(tokens.accentForeground)
                        .cornerRadius(7)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 8. Izin & About

    @ViewBuilder
    private func aboutPermissionsPane(tokens: HydraThemeTokens) -> some View {
        sectionHeader("Izin & About", subtitle: "Status izin macOS, penyimpanan lokal, dan kontrol aplikasi.", tokens: tokens)

        settingsCard(title: "Izin Sistem macOS", tokens: tokens) {
            permissionRow(
                title: "Lokasi Mac (Jadwal Sholat Otomatis)",
                granted: CLLocationManager().authorizationStatus == .authorized || CLLocationManager().authorizationStatus == .authorizedAlways,
                settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices",
                tokens: tokens
            )
            permissionRow(
                title: "Kamera (Cermin Meeting)",
                granted: AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
                settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera",
                tokens: tokens
            )
            permissionRow(
                title: "Screen Recording (HydraShot, QR & Color Picker)",
                granted: CGPreflightScreenCaptureAccess(),
                settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
                tokens: tokens
            )
            HStack {
                Text("System Audio Recording (Audio Mixer & Live EQ)")
                    .font(.system(size: 12))
                    .foregroundColor(tokens.textPrimary)
                Spacer()
                Text("Dipicu Otomatis")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(tokens.textSecondary)
                Button("Pengaturan") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }

        settingsCard(title: "HydraNotch v1.5", tokens: tokens) {
            HStack(spacing: 12) {
                if let fullLogo = HydraBrandAssets.fullLogoImage() {
                    Image(nsImage: fullLogo)
                        .renderingMode(.template)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .foregroundColor(tokens.textPrimary)
                        .frame(width: 48, height: 48)
                }
                Text("Semua data To-Do, Clipboard, Shelf file, dan Screen Time disimpan lokal di ~/Library/Application Support/HydraNotch. Pengaturan volume per aplikasi memakai CoreAudio Process Tap tanpa mengubah master volume Mac.")
                    .font(.system(size: 11))
                    .foregroundColor(tokens.textSecondary)
            }

            HStack(spacing: 8) {
                Button("Reset ke Default") {
                    showResetConfirm = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Restart HydraNotch") {
                    appState.restartApp()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button("Keluar Aplikasi") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .foregroundColor(HydraColors.crimsonAlert)
            }
            .alert("Reset semua pengaturan ke default?", isPresented: $showResetConfirm) {
                Button("Batal", role: .cancel) {}
                Button("Reset", role: .destructive) {
                    appState.resetSettingsToDefaults()
                }
            } message: {
                Text("Posisi notch, warna tema, lebar sayap, dan pintasan keyboard akan dikembalikan ke nilai awal.")
            }
        }
    }

    // MARK: - Reusable Settings Layout Helpers

    private func sectionHeader(_ title: String, subtitle: String, tokens: HydraThemeTokens) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(tokens.textPrimary)
            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundColor(tokens.textSecondary)
        }
    }

    private func settingsCard<Content: View>(title: String, tokens: HydraThemeTokens, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(tokens.textSecondary)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .foregroundColor(tokens.textPrimary)
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tokens.surface)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tokens.border, lineWidth: 1))
            .cornerRadius(10)
        }
    }

    private func shortcutRow(
        title: String,
        subtitle: String,
        enabled: Binding<Bool>,
        binding: Binding<ShortcutBinding>,
        target: ShortcutTarget,
        tokens: HydraThemeTokens
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(tokens.textPrimary)
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundColor(tokens.textSecondary)
            }
            Spacer()
            Toggle("", isOn: enabled)
                .labelsHidden()
            ShortcutRecorderButton(
                binding: binding,
                isRecording: recordingTarget == target,
                tokens: tokens,
                onStartRecord: { recordingTarget = target },
                onStopRecord: { recordingTarget = nil }
            )
        }
    }

    private func permissionRow(title: String, granted: Bool, settingsURL: String, tokens: HydraThemeTokens) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12))
                .foregroundColor(tokens.textPrimary)
            Spacer()
            Text(granted ? "Aktif" : "Belum Diberikan")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(granted ? tokens.accentText : tokens.alertText)
            Button("Pengaturan") {
                if let url = URL(string: settingsURL) {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }
}

private struct ShortcutRecorderButton: View {
    @Binding var binding: ShortcutBinding
    let isRecording: Bool
    let tokens: HydraThemeTokens
    let onStartRecord: () -> Void
    let onStopRecord: () -> Void

    @State private var monitor: Any?

    var body: some View {
        Button {
            if isRecording {
                stopListening()
            } else {
                startListening()
            }
        } label: {
            Text(isRecording ? "Tekan tombol..." : binding.displayText)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isRecording ? HydraColors.amberAlert.opacity(0.25) : tokens.subtle)
                .foregroundColor(isRecording ? HydraColors.amberAlert : tokens.textPrimary)
                .cornerRadius(7)
        }
        .buttonStyle(.plain)
        .onDisappear {
            if let m = monitor {
                NSEvent.removeMonitor(m)
                monitor = nil
            }
        }
    }

    private func startListening() {
        onStartRecord()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            guard !flags.isEmpty else {
                if event.keyCode == 53 {
                    stopListening()
                }
                return nil
            }
            var carbonMods: UInt32 = 0
            var parts: [String] = []
            if flags.contains(.control) { carbonMods |= UInt32(controlKey); parts.append("Ctrl") }
            if flags.contains(.option) { carbonMods |= UInt32(optionKey); parts.append("Option") }
            if flags.contains(.shift) { carbonMods |= UInt32(shiftKey); parts.append("Shift") }
            if flags.contains(.command) { carbonMods |= UInt32(cmdKey); parts.append("Cmd") }
            let keyChar: String
            if event.keyCode == 49 {
                keyChar = "Space"
            } else {
                let raw = (event.charactersIgnoringModifiers ?? "").uppercased()
                keyChar = raw.isEmpty ? "Key\(event.keyCode)" : raw
            }
            let label = (parts + [keyChar]).joined(separator: " + ")
            binding = ShortcutBinding(keyCode: UInt32(event.keyCode), carbonModifiers: carbonMods, displayText: label)
            stopListening()
            return nil
        }
    }

    private func stopListening() {
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
        onStopRecord()
    }
}
