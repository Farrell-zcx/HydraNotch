import AppKit
import SwiftUI
import UserNotifications

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private var appState: AppState!
    private var statusItem: NSStatusItem?
    private var notchController: NotchPanelController!
    private var floatingLyricsController: FloatingLyricsController!
    private var controlCenterController: ControlCenterWindowController!
    private var hydraShotController: HydraShotWindowController!

    public override init() {
        super.init()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        if Bundle.main.bundleIdentifier != nil {
            let center = UNUserNotificationCenter.current()
            center.delegate = self
            center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }

        appState = AppState()
        notchController = NotchPanelController(appState: appState)
        floatingLyricsController = FloatingLyricsController(appState: appState)
        controlCenterController = ControlCenterWindowController(appState: appState)
        hydraShotController = HydraShotWindowController(appState: appState)

        appState.onShowControlCenter = { [weak self] in
            self?.controlCenterController.show()
        }
        appState.onShowHydraShotEditor = { [weak self] image, initialMode in
            guard let self = self else { return }
            self.hydraShotController.open(image: image, accent: self.appState.settings.accentPreset, initialMode: initialMode)
        }
        appState.onPositionOrSizeChanged = { [weak self] in
            self?.notchController.updateGeometry(animated: true)
            self?.floatingLyricsController.syncVisibilityAndPosition()
        }
        appState.onFloatingLyricsStateChanged = { [weak self] in
            self?.floatingLyricsController.syncVisibilityAndPosition()
        }
        appState.onMenuBarVisibilityChanged = { [weak self] visible in
            self?.statusItem?.isVisible = visible
        }

        setupMenuBarItem()
        statusItem?.isVisible = appState.settings.showMenuBarIcon
        appState.startBackgroundServices()
        notchController.show()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        appState?.stopBackgroundServices()
    }

    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    private func setupMenuBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let btn = item.button {
            if let logo = HydraBrandAssets.emblemImage() {
                logo.size = NSSize(width: 17, height: 17)
                btn.image = logo
                btn.image?.accessibilityDescription = "HydraNotch"
            } else {
                btn.image = NSImage(systemSymbolName: "macwindow.on.rectangle", accessibilityDescription: "HydraNotch")
            }
        }
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Buka / Tutup Notch", action: #selector(toggleNotch), keyEquivalent: "n"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "HydraShot: Screenshot & Anotasi", action: #selector(triggerScreenshot), keyEquivalent: "s"))
        menu.addItem(NSMenuItem(title: "HydraShot: Scan QR Cepat", action: #selector(triggerQuickQR), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "HydraShot: Color Picker (HEX/RGB)", action: #selector(triggerColorPicker), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Pengaturan HydraNotch", action: #selector(openControlCenter), keyEquivalent: ","))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Keluar HydraNotch", action: #selector(quitApp), keyEquivalent: "q"))
        item.menu = menu
        self.statusItem = item
    }

    @objc private func toggleNotch() {
        appState.setExpanded(!appState.isExpanded, pin: !appState.isExpanded)
    }

    @objc private func triggerScreenshot() {
        appState.hydraShotService.captureInteractiveRegion()
    }

    @objc private func triggerQuickQR() {
        appState.hydraShotService.captureQuickQR()
    }

    @objc private func triggerColorPicker() {
        appState.colorPickerService.pickScreenColor()
    }

    @objc private func openControlCenter() {
        controlCenterController.show()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
