import SwiftUI

public struct NotchRootView: View {
    @ObservedObject public var appState: AppState
    public let onDragChanged: (CGSize, Bool) -> Void

    @State private var lastDragTranslation: CGSize = .zero

    public init(appState: AppState, onDragChanged: @escaping (CGSize, Bool) -> Void) {
        self.appState = appState
        self.onDragChanged = onDragChanged
    }

    public var body: some View {
        let isDocked = appState.settings.notchPosition.isDockedToTopEdge
        let shape = NotchShape(dockedTop: isDocked, radius: appState.isExpanded ? 18 : (isDocked ? 11 : 17))
        let tokens = HydraThemeTokens.forNotch(settings: appState.settings)
        let surfaceStyle = appState.settings.notchSurfaceStyle

        Group {
            if appState.isExpanded {
                expandedBody(tokens: tokens, isDocked: isDocked)
            } else {
                collapsedPill(tokens: tokens, isDocked: isDocked)
            }
        }
        .background(
            ZStack {
                if appState.isExpanded || !isDocked {
                    switch surfaceStyle {
                    case .pureBlack:
                        HydraColors.notchHardwareBlack
                    case .obsidianGlass:
                        GlassBackdropView(material: .hudWindow, blendingMode: .behindWindow, isDark: true)
                        HydraColors.notchObsidian.opacity(0.76)
                    case .frostedLight:
                        GlassBackdropView(material: .hudWindow, blendingMode: .behindWindow, isDark: false)
                        HydraColors.frostLight.opacity(0.84)
                    }
                } else {
                    // Hardware black merges cleanly with the MacBook Air M5 physical camera notch
                    HydraColors.notchHardwareBlack
                }
            }
        )
        .clipShape(shape)
        .overlay(
            shape.stroke(
                LinearGradient(
                    colors: [
                        (surfaceStyle.isDark ? Color.white : Color.black).opacity(appState.isExpanded || !isDocked ? 0.22 : 0.10),
                        (surfaceStyle.isDark ? Color.white : Color.black).opacity(appState.isExpanded || !isDocked ? 0.06 : 0.04)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 1
            )
        )
        .preferredColorScheme(appState.isExpanded && !surfaceStyle.isDark ? .light : .dark)
        .onExitCommand {
            if appState.isExpanded {
                appState.setExpanded(false)
            }
        }
    }

    private func collapsedPill(tokens: HydraThemeTokens, isDocked: Bool) -> some View {
        let metrics = appState.hardwareMetrics
        let collapsedTokens = HydraThemeTokens(isDark: true, isGlassSurface: false, accent: appState.settings.accentPreset, surfaceStyle: .pureBlack)
        let wingAccent = collapsedTokens.accentText

        return HStack(spacing: 0) {
            // Left wing beside physical camera notch (live adjustable 0.3 to 1.2 cm)
            HStack(spacing: 4) {
                if let art = appState.mediaService.artworkImage, !appState.mediaService.track.title.isEmpty {
                    Image(nsImage: art)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 16, height: 16)
                        .cornerRadius(4)
                } else if appState.settings.showMascotWhenIdle {
                    HydraMascotView(mood: appState.currentMood, size: 15, accentColor: wingAccent)
                } else {
                    Image(systemName: "sparkle")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(wingAccent)
                }
            }
            .frame(width: isDocked && metrics.hasPhysicalNotch ? metrics.wingWidthPoints : nil, alignment: .center)
            .padding(.leading, isDocked && metrics.hasPhysicalNotch ? 0 : 12)

            if isDocked && metrics.hasPhysicalNotch {
                Spacer()
                    .frame(width: metrics.physicalNotchWidth)
            } else {
                Spacer(minLength: 10)
            }

            // Right wing beside physical camera notch
            collapsedRightWing(tokens: collapsedTokens, wingPoints: isDocked && metrics.hasPhysicalNotch ? metrics.wingWidthPoints : 60)
                .frame(width: isDocked && metrics.hasPhysicalNotch ? metrics.wingWidthPoints : nil, alignment: .center)
                .padding(.trailing, isDocked && metrics.hasPhysicalNotch ? 0 : 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            appState.setExpanded(true, pin: true)
        }
        .gesture(dragGesture)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("HydraNotch. Arahkan kursor atau klik untuk membuka panel.")
    }

    @ViewBuilder
    private func collapsedRightWing(tokens: HydraThemeTokens, wingPoints: CGFloat) -> some View {
        let batt = appState.batteryService.snapshot
        let showExpandedWingText = wingPoints >= 42
        let waveColor = appState.settings.coloredWaveform ? tokens.accentText : HydraColors.textPrimaryDark
        let eqBarCount = wingPoints >= 40 ? 5 : 3

        if appState.settings.showMonitorAlertInClosedWing && appState.hasActiveTaskLogAlert {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(HydraColors.amberAlert)
        } else if appState.alertPillMessage != nil {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(HydraColors.amberAlert)
        } else if appState.focusService.isRunning {
            if showExpandedWingText {
                Text(appState.focusService.formattedRemaining)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(tokens.accentText)
            } else {
                Image(systemName: "timer")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(tokens.accentText)
            }
        } else if !appState.mediaService.track.title.isEmpty {
            LiveEqualizerBarsView(
                spectrumStore: appState.audioSpectrumStore,
                isPlaying: appState.mediaService.track.isPlaying,
                isLiveEnabled: appState.settings.liveEqualizerEnabled,
                barCount: eqBarCount,
                accentColor: waveColor
            )
        } else if appState.settings.showBatteryInClosedWing && batt.hasBattery && (batt.isCharging || batt.isLowBattery) {
            HStack(spacing: 2) {
                Image(systemName: batt.isCharging ? "bolt.fill" : "battery.25percent")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(batt.isCharging ? HydraColors.jadeBright : HydraColors.amberAlert)
                if showExpandedWingText && appState.settings.showBatteryPercentage {
                    Text("\(batt.percentage)%")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundColor(HydraColors.textPrimaryDark)
                }
            }
        } else if showExpandedWingText, let next = appState.healthService.nextPrayer {
            Text(next.formattedTime)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundColor(tokens.textSecondary)
        } else {
            Circle()
                .fill(tokens.accentText.opacity(0.85))
                .frame(width: 5, height: 5)
        }
    }

    // Gliese-parity single-row BoringHeader flanking the physical camera notch
    private func expandedBody(tokens: HydraThemeTokens, isDocked: Bool) -> some View {
        let notchGap = (isDocked && appState.hardwareMetrics.hasPhysicalNotch) ? appState.hardwareMetrics.physicalNotchWidth : 0
        let headerHeight = (isDocked && appState.hardwareMetrics.hasPhysicalNotch) ? appState.hardwareMetrics.physicalNotchHeight : 32

        return VStack(spacing: 8) {
            HStack(spacing: 0) {
                // Left of physical camera notch: single-row Gliese tab selector (respects modular visibility)
                HStack(spacing: 2) {
                    ForEach(appState.visibleTabs) { tab in
                        let selected = appState.selectedTab == tab
                        let showAlertDot = (tab == .monitor && appState.hasActiveTaskLogAlert)
                        Button {
                            appState.selectTab(tab)
                        } label: {
                            HStack(spacing: 3) {
                                ZStack(alignment: .topTrailing) {
                                    Image(systemName: tab.symbolName)
                                        .font(.system(size: 10, weight: selected ? .semibold : .medium))
                                    if showAlertDot {
                                        Circle()
                                            .fill(HydraColors.amberAlert)
                                            .frame(width: 4.5, height: 4.5)
                                            .offset(x: 2, y: -2)
                                    }
                                }
                                if selected {
                                    Text(tab.title)
                                        .font(.system(size: 10, weight: .semibold))
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, selected ? 7 : 5)
                            .frame(height: 22)
                            .background(selected ? tokens.accentFill : Color.clear)
                            .foregroundColor(selected ? tokens.accentForeground : tokens.textSecondary)
                            .cornerRadius(7)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(tab.title)
                        .accessibilityLabel(tab.title)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Center gap: physical camera notch (also draggable when in Island/Custom mode)
                if notchGap > 0 {
                    Color.clear
                        .frame(width: notchGap, height: headerHeight)
                        .contentShape(Rectangle())
                        .gesture(dragGesture)
                } else {
                    Spacer(minLength: 12)
                        .contentShape(Rectangle())
                        .gesture(dragGesture)
                }

                // Right of physical camera notch: Live Battery Pill + compact action buttons
                HStack(spacing: 5) {
                    if appState.settings.showBatteryInNotch && appState.batteryService.snapshot.hasBattery {
                        batteryPill(tokens: tokens)
                    }

                    if let nudge = appState.alertPillMessage ?? appState.healthService.activeNudgeBanner {
                        Button {
                            appState.dismissNudge()
                        } label: {
                            Image(systemName: "bell.badge.fill")
                                .font(.system(size: 10))
                                .foregroundColor(HydraColors.amberAlert)
                                .frame(width: 22, height: 22)
                                .background(tokens.surface)
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .help(nudge)
                        .accessibilityLabel("Tutup pengingat")
                    }

                    // HydraShot quick button: left-click triggers Screenshot immediately; right-click opens QR & Color Picker menu
                    headerIconButton(
                        symbol: "camera.metering.center.weighted",
                        helpText: "HydraShot: Klik untuk Screenshot, klik kanan untuk Scan QR & Color Picker",
                        tokens: tokens
                    ) {
                        appState.hydraShotService.captureInteractiveRegion()
                    }
                    .contextMenu {
                        Button("Screenshot & Anotasi") {
                            appState.hydraShotService.captureInteractiveRegion()
                        }
                        Button("Scan QR Cepat") {
                            appState.hydraShotService.captureQuickQR()
                        }
                        Button("Color Picker (HEX / RGB)") {
                            appState.colorPickerService.pickScreenColor()
                        }
                    }
                    headerIconButton(symbol: "gearshape", helpText: "Pengaturan HydraNotch", tokens: tokens) {
                        appState.onShowControlCenter?()
                    }
                    headerIconButton(
                        symbol: appState.isPinnedOpen ? "pin.fill" : "pin",
                        helpText: appState.isPinnedOpen ? "Lepas pin" : "Pin agar tetap terbuka",
                        accent: appState.isPinnedOpen,
                        tokens: tokens
                    ) {
                        appState.isPinnedOpen.toggle()
                    }
                    headerIconButton(symbol: "xmark", helpText: "Tutup (Esc)", tokens: tokens) {
                        appState.setExpanded(false)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: headerHeight)
            .padding(.horizontal, 12)
            .padding(.top, isDocked && appState.hardwareMetrics.hasPhysicalNotch ? 0 : 4)

            // Active compact section body directly under the single Gliese header
            Group {
                switch appState.selectedTab {
                case .media:
                    MediaTabView(
                        media: appState.mediaService,
                        spectrumStore: appState.audioSpectrumStore,
                        settings: appState.settings,
                        isFloatingLyricsEnabled: appState.isFloatingLyricsEnabled,
                        onToggleFloatingLyrics: { appState.toggleFloatingLyrics() },
                        tokens: tokens
                    )
                case .audio:
                    AudioTabView(mixer: appState.audioMixerService, tokens: tokens)
                case .focus:
                    FocusTabView(focus: appState.focusService, tokens: tokens)
                case .todo:
                    TodoTabView(todo: appState.todoService, tokens: tokens)
                case .board:
                    BoardShelfTabView(board: appState.clipboardShelfService, settings: appState.settings, tokens: tokens)
                case .mirror:
                    MirrorTabView(mirror: appState.cameraMirrorService, shapeStyle: appState.settings.mirrorShape, tokens: tokens)
                case .health:
                    HealthPrayerTabView(health: appState.healthService, settings: appState.settings, tokens: tokens)
                case .monitor:
                    SystemMonitorTabView(monitor: appState.systemMonitorService, settings: appState.settings, tokens: tokens)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func batteryPill(tokens: HydraThemeTokens) -> some View {
        let batt = appState.batteryService.snapshot
        let iconColor: Color = {
            if batt.isCharging { return HydraColors.jadeBright }
            if batt.isLowBattery || batt.isLowPowerMode { return HydraColors.amberAlert }
            return tokens.textPrimary
        }()

        return HStack(spacing: 3) {
            Image(systemName: batt.symbolName)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(iconColor)
            if appState.settings.showBatteryPercentage {
                Text("\(batt.percentage)%")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(tokens.textPrimary)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 22)
        .background(tokens.surface)
        .cornerRadius(6)
        .help("\(batt.percentage)% (\(batt.statusText))")
        .accessibilityLabel("Baterai \(batt.percentage) persen, \(batt.statusText)")
    }

    private func headerIconButton(
        symbol: String,
        helpText: String,
        accent: Bool = false,
        tokens: HydraThemeTokens,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(accent ? tokens.accentForeground : tokens.textSecondary)
                .frame(width: 22, height: 22)
                .background(accent ? tokens.accentFill : tokens.surface)
                .cornerRadius(6)
        }
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityLabel(helpText)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                let delta = CGSize(
                    width: value.translation.width - lastDragTranslation.width,
                    height: value.translation.height - lastDragTranslation.height
                )
                lastDragTranslation = value.translation
                onDragChanged(delta, false)
            }
            .onEnded { _ in
                lastDragTranslation = .zero
                onDragChanged(.zero, true)
            }
    }
}

public struct NotchShape: Shape {
    public let dockedTop: Bool
    public let radius: CGFloat

    public func path(in rect: CGRect) -> Path {
        if !dockedTop {
            return Path(roundedRect: rect, cornerRadius: radius)
        }
        var p = Path()
        let r = min(radius, min(rect.width, rect.height) / 2)
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addArc(
            center: CGPoint(x: rect.maxX - r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(0),
            endAngle: .degrees(90),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addArc(
            center: CGPoint(x: rect.minX + r, y: rect.maxY - r),
            radius: r,
            startAngle: .degrees(90),
            endAngle: .degrees(180),
            clockwise: false
        )
        p.closeSubpath()
        return p
    }
}
