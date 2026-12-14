import AppKit
import Combine
import Foundation
import SwiftUI

@MainActor
public final class AppState: ObservableObject {
    @Published public var settings: AppSettings {
        didSet {
            persistence.save(settings, filename: settingsFilename)
            applySettingsChange()
        }
    }
    @Published public var isExpanded: Bool = false
    @Published public var isPinnedOpen: Bool = false
    @Published public var selectedTab: NotchTab = .media
    @Published public var isHiddenForFullscreen: Bool = false
    @Published public var alertPillMessage: String?
    @Published public var hardwareMetrics: HardwareNotchMetrics

    public let persistence: PersistenceService
    public let mediaService: MediaService
    public let focusService: FocusTimerService
    public let todoService: TodoService
    public let clipboardShelfService: ClipboardShelfService
    public let audioMixerService: AudioMixerService
    public let cameraMirrorService: CameraMirrorService
    public let healthService: RemindersHealthService
    public let hydraTypeService: HydraTypeService
    public let hydraShotService: HydraShotService
    public let batteryService: BatteryService

    public var onShowControlCenter: (() -> Void)?
    public var onShowHydraShotEditor: ((NSImage) -> Void)?
    public var onPositionOrSizeChanged: (() -> Void)?
    public var onMenuBarVisibilityChanged: ((Bool) -> Void)?

    private let settingsFilename = "settings.json"
    private var cancellables: Set<AnyCancellable> = []
    private var fullscreenTimer: Timer?
    private var alertDismissTask: Task<Void, Never>?

    public init(persistence: PersistenceService = PersistenceService()) {
        self.persistence = persistence
        let loadedSettings = persistence.load(AppSettings.self, filename: settingsFilename) ?? AppSettings()
        self.settings = loadedSettings
        self.selectedTab = loadedSettings.rememberLastTab ? loadedSettings.lastOpenedTab : .media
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
        self.hydraTypeService = HydraTypeService()
        self.hydraShotService = HydraShotService()
        self.batteryService = BatteryService()

        wireCallbacks()
        applySettingsChange()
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

        fullscreenTimer?.invalidate()
        fullscreenTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.checkFullscreen()
                if self.isExpanded && self.selectedTab == .audio {
                    self.audioMixerService.refresh()
                }
            }
        }
    }

    public func stopBackgroundServices() {
        mediaService.stop()
        todoService.stopMonitoring()
        clipboardShelfService.stop()
        cameraMirrorService.stopCamera()
        healthService.stop()
        batteryService.stop()
        audioMixerService.stop()
        fullscreenTimer?.invalidate()
        HotkeyService.shared.unregisterAll()
    }

    public var currentMood: HydraMood {
        if hydraTypeService.status == .listening { return .listening }
        if alertPillMessage != nil || healthService.activeNudgeBanner != nil { return .alert }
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
        onPositionOrSizeChanged?()
    }

    public func setExpanded(_ expanded: Bool, pin: Bool = false) {
        if expanded {
            if !settings.rememberLastTab {
                selectedTab = .media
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
        onPositionOrSizeChanged?()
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
        hydraShotService.onImageCaptured = { [weak self] img in
            self?.onShowHydraShotEditor?(img)
        }

        mediaService.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        focusService.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        healthService.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        hydraTypeService.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        batteryService.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
    }

    private func applySettingsChange() {
        refreshHardwareMetrics()
        focusService.updateDurations(
            focus: settings.focusMinutes,
            shortBreak: settings.shortBreakMinutes,
            longBreak: settings.longBreakMinutes
        )
        healthService.configure(settings: settings)
        hydraTypeService.configure(settings: settings)
        HotkeyService.shared.registerAll(
            toggleNotchEnabled: settings.toggleNotchHotkeyEnabled,
            toggleNotchBinding: settings.toggleNotchHotkey,
            onToggleNotch: { [weak self] in
                Task { @MainActor in
                    guard let self = self else { return }
                    self.setExpanded(!self.isExpanded, pin: !self.isExpanded)
                }
            },
            dictationEnabled: settings.dictationEnabled,
            dictationBinding: settings.dictationHotkey,
            onDictation: { [weak self] in
                Task { @MainActor in
                    guard let self = self else { return }
                    self.hydraTypeService.toggleDictation(settings: self.settings)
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
        onMenuBarVisibilityChanged?(settings.showMenuBarIcon)
        onPositionOrSizeChanged?()
    }

    private func checkFullscreen() {
        switch settings.fullscreenBehavior {
        case .neverHide:
            if isHiddenForFullscreen {
                isHiddenForFullscreen = false
                onPositionOrSizeChanged?()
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
            if hidden && isExpanded {
                setExpanded(false)
            } else {
                onPositionOrSizeChanged?()
            }
        }
    }
}
