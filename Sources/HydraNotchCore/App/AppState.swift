import AppKit
import Combine
import Foundation
import SwiftUI

@MainActor
public final class AppState: ObservableObject {
    @Published public var settings: AppSettings {
        didSet {
            persistence.save(settings, filename: settingsFilename)
            if settings.liveEqualizerEnabled && !oldValue.liveEqualizerEnabled {
                audioMixerService.resetEqualizerPermissionRetry()
            }
            applySettingsChange()
        }
    }
    @Published public var isExpanded: Bool = false
    @Published public var isPinnedOpen: Bool = false
    @Published public var isFloatingLyricsEnabled: Bool = false {
        didSet {
            updateLyricsPrecisionMode()
            onFloatingLyricsStateChanged?()
        }
    }
    @Published public var selectedTab: NotchTab = .media
    @Published public var isHiddenForFullscreen: Bool = false
    @Published public var alertPillMessage: String?
    @Published public var hardwareMetrics: HardwareNotchMetrics

    public private(set) var lastExternalApp: NSRunningApplication?

    public let persistence: PersistenceService
    public let mediaService: MediaService
    public let focusService: FocusTimerService
    public let todoService: TodoService
    public let clipboardShelfService: ClipboardShelfService
    public let audioMixerService: AudioMixerService
    public let cameraMirrorService: CameraMirrorService
    public let healthService: RemindersHealthService
    public let hydraShotService: HydraShotService
    public let colorPickerService: HydraColorPickerService
    public let batteryService: BatteryService
    public let systemMonitorService: SystemAgentMonitorService

    public var audioSpectrumStore: AudioSpectrumStore {
        audioMixerService.spectrumStore
    }

    public var visibleTabs: [NotchTab] {
        settings.visibleTabs
    }

    public var hasActiveTaskLogAlert: Bool {
        settings.taskLogGuardEnabled && !systemMonitorService.activeUnacknowledgedAlerts.isEmpty
    }

    public var onShowControlCenter: (() -> Void)?
    public var onShowHydraShotEditor: ((NSImage, HydraShotInitialMode) -> Void)?
    public var onPositionOrSizeChanged: (() -> Void)?
    public var onFloatingLyricsStateChanged: (() -> Void)?
    public var onMenuBarVisibilityChanged: ((Bool) -> Void)?

    private let settingsFilename = "settings.json"
    private var cancellables: Set<AnyCancellable> = []
    private var fullscreenTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var alertDismissTask: Task<Void, Never>?
    private var isDisplayAsleep: Bool = false

    public init(persistence: PersistenceService = PersistenceService()) {
        self.persistence = persistence
        let loadedSettings = persistence.load(AppSettings.self, filename: settingsFilename) ?? AppSettings()
        self.settings = loadedSettings
        let initialTab = loadedSettings.rememberLastTab ? loadedSettings.lastOpenedTab : .media
        self.selectedTab = loadedSettings.isTabVisible(initialTab) ? initialTab : (loadedSettings.visibleTabs.first ?? .media)
        self.hardwareMetrics = HardwareNotchMetrics.measure(
            for: NSScreen.main ?? NSScreen.screens.first,
            wingWidthCm: loadedSettings.wingWidthCm
        )

        self.mediaService = MediaService()
        self.focusService = FocusTimerService(
            focusMinutes: loadedSettings.focusMinutes,
            shortBreakMinutes: loadedSettings.shortBreakMinutes,
            longBreakMinutes: loadedSettings.longBreakMinutes
        )
        self.todoService = TodoService(persistence: persistence)
        self.clipboardShelfService = ClipboardShelfService(persistence: persistence)
        self.audioMixerService = AudioMixerService()
        self.cameraMirrorService = CameraMirrorService()
        self.healthService = RemindersHealthService(persistence: persistence)
        self.hydraShotService = HydraShotService()
        self.colorPickerService = HydraColorPickerService()
        self.batteryService = BatteryService()
        self.systemMonitorService = SystemAgentMonitorService()

        captureExternalAppSnapshot()
        wireCallbacks()
        applySettingsChange()
    }

    public func captureExternalAppSnapshot() {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier != Bundle.main.bundleIdentifier else {
            return
        }
        lastExternalApp = front
    }

    public func restoreExternalFocus() {
        guard let target = lastExternalApp, !target.isTerminated else { return }
        NSApp.yieldActivation(to: target)
        target.activate(options: [])
    }

    public func refreshHardwareMetrics() {
        hardwareMetrics = HardwareNotchMetrics.measure(
            for: NSScreen.main ?? NSScreen.screens.first,
            wingWidthCm: settings.wingWidthCm
        )
    }

    public func startBackgroundServices() {
        mediaService.start()
        todoService.startMonitoring()
        clipboardShelfService.start()
        audioMixerService.refresh()
        healthService.start()
        batteryService.start()
        systemMonitorService.start()

        fullscreenTimer?.invalidate()
        let fsTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                if self.settings.fullscreenBehavior != .neverHide {
                    self.checkFullscreen()
                }
                if self.isExpanded && self.selectedTab == .audio {
                    self.audioMixerService.refresh()
                }
            }
        }
        fsTimer.tolerance = 0.8
        fullscreenTimer = fsTimer

        if workspaceObservers.isEmpty {
            let nc = NSWorkspace.shared.notificationCenter
            let appObs = nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                Task { @MainActor in
                    guard let self = self else { return }
                    if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                       app.bundleIdentifier != Bundle.main.bundleIdentifier {
                        self.lastExternalApp = app
                    } else {
                        self.captureExternalAppSnapshot()
                    }
                    self.checkFullscreen()
                }
            }
            let spaceObs = nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.checkFullscreen() }
            }
            let sleepObs = nc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isDisplayAsleep = true
                    self?.syncLiveEqualizer()
                }
            }
            let wakeObs = nc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.isDisplayAsleep = false
                    self?.syncLiveEqualizer()
                }
            }
            workspaceObservers = [appObs, spaceObs, sleepObs, wakeObs]
        }
        syncLiveEqualizer()
    }

    public func stopBackgroundServices() {
        mediaService.stop()
        todoService.stopMonitoring()
        clipboardShelfService.stop()
        cameraMirrorService.stopCamera()
        healthService.stop()
        batteryService.stop()
        audioMixerService.stop()
        systemMonitorService.setDetailPollingActive(false)
        systemMonitorService.stop()
        fullscreenTimer?.invalidate()
        for obs in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
        workspaceObservers.removeAll()
        HotkeyService.shared.unregisterAll()
    }

    public var currentMood: HydraMood {
        if alertPillMessage != nil || healthService.activeNudgeBanner != nil || hasActiveTaskLogAlert {
            return .alert
        }
        if focusService.isRunning {
            return focusService.phase == .focus ? .focus : .breakTime
        }
        if mediaService.track.isPlaying { return .playing }
        return .idle
    }

    public func showNudge(_ message: String) {
        alertPillMessage = message
        alertDismissTask?.cancel()
        alertDismissTask = Task {
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            if !Task.isCancelled {
                self.alertPillMessage = nil
            }
        }
    }

    public func dismissNudge() {
        alertDismissTask?.cancel()
        alertPillMessage = nil
        healthService.dismissBanner()
    }

    public func toggleFloatingLyrics() {
        isFloatingLyricsEnabled.toggle()
    }

    public func selectTab(_ tab: NotchTab) {
        selectedTab = tab
        if settings.rememberLastTab && settings.lastOpenedTab != tab {
            settings.lastOpenedTab = tab
        }
        if tab == .audio {
            audioMixerService.refresh()
        }
        if tab != .mirror {
            cameraMirrorService.stopCamera()
        }
        syncMonitorDetailPolling()
        onPositionOrSizeChanged?()
    }

    public func openBoardForDrop() {
        var changed = false
        if selectedTab != .board {
            selectedTab = .board
            changed = true
        }
        if !isExpanded {
            captureExternalAppSnapshot()
            isExpanded = true
            changed = true
        }
        syncMonitorDetailPolling()
        if changed {
            onPositionOrSizeChanged?()
            onFloatingLyricsStateChanged?()
        }
    }

    public func setExpanded(_ expanded: Bool, pin: Bool = false) {
        if expanded {
            captureExternalAppSnapshot()
            if !settings.rememberLastTab {
                selectedTab = settings.visibleTabs.first ?? .media
            } else if !settings.isTabVisible(selectedTab) {
                selectedTab = settings.visibleTabs.first ?? .media
            }
            isExpanded = true
            if pin { isPinnedOpen = true }
            if selectedTab == .audio {
                audioMixerService.refresh()
            }
            batteryService.refresh()
        } else {
            isExpanded = false
            isPinnedOpen = false
            cameraMirrorService.stopCamera()
        }
        syncMonitorDetailPolling()
        onPositionOrSizeChanged?()
        onFloatingLyricsStateChanged?()
    }

    public func resetSettingsToDefaults() {
        settings = AppSettings()
    }

    public func restartApp() {
        let bundleURL = Bundle.main.bundleURL
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        task.arguments = ["-n", bundleURL.path]
        try? task.run()
        NSApp.terminate(nil)
    }

    private func syncMonitorDetailPolling() {
        systemMonitorService.setDetailPollingActive(isExpanded && selectedTab == .monitor)
    }

    private func syncLiveEqualizer() {
        audioMixerService.syncLiveEqualizer(
            enabled: settings.liveEqualizerEnabled,
            isPlaying: mediaService.track.isPlaying,
            activeBundleID: mediaService.track.bundleIdentifier,
            runningAudioApps: mediaService.activeAudioApps,
            isDisplayAsleepOrHidden: isHiddenForFullscreen || isDisplayAsleep
        )
    }

    private func updateLyricsPrecisionMode() {
        let hasLyricsContent = !mediaService.lyrics.isEmpty || !mediaService.plainLyrics.isEmpty
        let active = isFloatingLyricsEnabled && mediaService.track.isPlaying && hasLyricsContent
        mediaService.setHighPrecisionLyricsMode(active)
    }

    private func wireCallbacks() {
        focusService.onPhaseFinished = { [weak self] finished in
            let msg = finished == .focus ? "Fokus selesai, waktunya istirahat" : "Istirahat selesai, lanjut fokus"
            self?.showNudge(msg)
        }
        todoService.onTaskDue = { [weak self] item in
            self?.showNudge("To-Do: \(item.title)")
        }
        healthService.onAlertTriggered = { [weak self] msg in
            self?.showNudge(msg)
        }
        hydraShotService.onImageCaptured = { [weak self] img, initialMode in
            self?.onShowHydraShotEditor?(img, initialMode)
        }
        colorPickerService.onColorPicked = { [weak self] info in
            self?.showNudge("Warna \(info.hex) (\(info.rgb)) disalin ke clipboard")
        }
        systemMonitorService.onTaskLogAlertTriggered = { [weak self] alert in
            self?.showNudge("Log agent besar: \(alert.filename) (\(String(format: "%.1f MB", alert.sizeMB)))")
        }

        mediaService.objectWillChange.sink { [weak self] _ in
            guard let self = self else { return }
            self.objectWillChange.send()
            DispatchQueue.main.async { [weak self] in
                self?.updateLyricsPrecisionMode()
                self?.syncLiveEqualizer()
                self?.onFloatingLyricsStateChanged?()
            }
        }.store(in: &cancellables)
        focusService.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        healthService.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        clipboardShelfService.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        batteryService.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)

        // Only forward alert state changes from systemMonitorService so 3s detail ticks never redraw unrelated views
        systemMonitorService.$taskLogAlerts
            .dropFirst()
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        systemMonitorService.$dismissedAlertPaths
            .dropFirst()
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    private func applySettingsChange() {
        refreshHardwareMetrics()
        if !settings.isTabVisible(selectedTab) {
            selectedTab = settings.visibleTabs.first ?? .media
            syncMonitorDetailPolling()
        }
        focusService.updateDurations(
            focus: settings.focusMinutes,
            shortBreak: settings.shortBreakMinutes,
            longBreak: settings.longBreakMinutes
        )
        healthService.configure(settings: settings)
        systemMonitorService.configure(settings: settings)
        HotkeyService.shared.registerAll(
            toggleNotchEnabled: settings.toggleNotchHotkeyEnabled,
            toggleNotchBinding: settings.toggleNotchHotkey,
            onToggleNotch: { [weak self] in
                Task { @MainActor in
                    guard let self = self else { return }
                    self.setExpanded(!self.isExpanded, pin: !self.isExpanded)
                }
            },
            screenshotEnabled: settings.screenshotEnabled,
            screenshotBinding: settings.screenshotHotkey,
            onScreenshot: { [weak self] in
                Task { @MainActor in
                    self?.hydraShotService.captureInteractiveRegion()
                }
            }
        )
        syncLiveEqualizer()
        onMenuBarVisibilityChanged?(settings.showMenuBarIcon)
        onPositionOrSizeChanged?()
        onFloatingLyricsStateChanged?()
    }

    private func checkFullscreen() {
        switch settings.fullscreenBehavior {
        case .neverHide:
            if isHiddenForFullscreen {
                isHiddenForFullscreen = false
                syncLiveEqualizer()
                onPositionOrSizeChanged?()
                onFloatingLyricsStateChanged?()
            }
            return
        case .hideAll:
            let fs = FullscreenDetector.isFrontAppFullscreen()
            applyFullscreenState(fs)
        case .hideMediaOnly:
            let fs = FullscreenDetector.isFrontAppFullscreen()
            guard fs else {
                applyFullscreenState(false)
                return
            }
            let frontBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier?.lowercased() ?? ""
            let mediaBundle = mediaService.track.bundleIdentifier.lowercased()
            let knownVideoApps = ["safari", "brave", "zen", "chrome", "firefox", "vlc", "iina", "quicktime", "tv", "spotify", "netflix", "arc"]
            let isMediaApp = (!mediaBundle.isEmpty && frontBundle == mediaBundle) || knownVideoApps.contains { frontBundle.contains($0) }
            applyFullscreenState(isMediaApp)
        }
    }

    private func applyFullscreenState(_ hidden: Bool) {
        if hidden != isHiddenForFullscreen {
            isHiddenForFullscreen = hidden
            syncLiveEqualizer()
            if hidden && isExpanded {
                setExpanded(false)
            } else {
                onPositionOrSizeChanged?()
                onFloatingLyricsStateChanged?()
            }
        }
    }
}
