import AppKit
import SwiftUI

public final class HydraNotchPanel: NSPanel {
    public var allowKeyFocus: Bool = false

    public override var canBecomeKey: Bool { allowKeyFocus }
    public override var canBecomeMain: Bool { false }
}

@MainActor
public final class NotchPanelController {
    private let panel: HydraNotchPanel
    private let appState: AppState
    private var hoverTimer: Timer?
    private var hoverExpandTask: Task<Void, Never>?
    private var hoverCollapseTask: Task<Void, Never>?
    private var isDragging = false

    public static let collapsedIslandSize = CGSize(width: 245, height: 34)

    public init(appState: AppState) {
        self.appState = appState
        self.panel = HydraNotchPanel(
            contentRect: NSRect(origin: .zero, size: appState.hardwareMetrics.collapsedDockedSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        configurePanel()
        setupMouseMonitor()
    }

    public func show() {
        appState.refreshHardwareMetrics()
        updateGeometry(animated: false)
        panel.orderFrontRegardless()
    }

    public func updateGeometry(animated: Bool = true) {
        // Apply privacy & shadow settings live
        panel.sharingType = appState.settings.hideFromScreenRecording ? .none : .readOnly
        panel.hasShadow = appState.settings.enableWindowShadow

        if appState.isHiddenForFullscreen {
            panel.orderOut(nil)
            return
        }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }

        let screen = NSScreen.main ?? NSScreen.screens.first
        let metrics = HardwareNotchMetrics.measure(for: screen, wingWidthCm: appState.settings.wingWidthCm)
        if metrics != appState.hardwareMetrics {
            appState.hardwareMetrics = metrics
        }

        let targetSize: CGSize
        if appState.isExpanded {
            targetSize = appState.selectedTab.compactExpandedSize
        } else if appState.settings.notchPosition.isDockedToTopEdge {
            targetSize = metrics.collapsedDockedSize
        } else {
            targetSize = Self.collapsedIslandSize
        }

        panel.allowKeyFocus = appState.isExpanded

        guard let activeScreen = screen else { return }
        let origin = appState.settings.notchPosition.origin(
            on: activeScreen.frame,
            visibleFrame: activeScreen.visibleFrame,
            panelSize: targetSize,
            customNormalized: appState.settings.customOriginNormalized
        )
        let targetFrame = NSRect(origin: origin, size: targetSize)

        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }

        if appState.isExpanded {
            panel.makeKey()
        }
    }

    public func handleDragDelta(_ translation: CGSize, ended: Bool) {
        isDragging = !ended
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        var frame = panel.frame
        frame.origin.x += translation.width
        frame.origin.y -= translation.height
        frame.origin.x = min(max(frame.origin.x, screen.frame.minX + 8), screen.frame.maxX - frame.width - 8)
        frame.origin.y = min(max(frame.origin.y, screen.frame.minY + 8), screen.frame.maxY - frame.height)
        panel.setFrame(frame, display: true)

        if ended {
            let denomX = max(1, screen.frame.width - frame.width)
            let denomY = max(1, screen.frame.height - frame.height)
            let norm = CGPoint(
                x: (frame.origin.x - screen.frame.minX) / denomX,
                y: (frame.origin.y - screen.frame.minY) / denomY
            )
            appState.settings.customOriginNormalized = norm
            appState.settings.notchPosition = .custom
        }
    }

    private func configurePanel() {
        panel.isFloatingPanel = true
        panel.level = .statusBar + 1
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = appState.settings.enableWindowShadow
        panel.sharingType = appState.settings.hideFromScreenRecording ? .none : .readOnly
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false

        let rootView = NotchRootView(
            appState: appState,
            onDragChanged: { [weak self] delta, ended in
                self?.handleDragDelta(delta, ended: ended)
            }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = panel.contentView?.bounds ?? .zero
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
    }

    private func setupMouseMonitor() {
        hoverTimer?.invalidate()
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateHover()
            }
        }
    }

    private func evaluateHover() {
        guard !isDragging,
              !appState.isHiddenForFullscreen,
              appState.settings.hoverToExpand,
              !appState.isPinnedOpen else {
            return
        }

        let mouseLoc = NSEvent.mouseLocation
        let hitMargin: CGFloat = appState.isExpanded ? 14 : 6
        let expandedHitRect = panel.frame.insetBy(dx: -hitMargin, dy: -hitMargin)
        let isInside = expandedHitRect.contains(mouseLoc)

        if isInside && !appState.isExpanded {
            hoverCollapseTask?.cancel()
            hoverCollapseTask = nil
            if hoverExpandTask == nil {
                let delayNs = UInt64(min(max(appState.settings.hoverDelaySeconds, 0.05), 0.60) * 1_000_000_000)
                hoverExpandTask = Task {
                    try? await Task.sleep(nanoseconds: delayNs)
                    if !Task.isCancelled && !self.appState.isExpanded {
                        self.appState.setExpanded(true, pin: false)
                    }
                    self.hoverExpandTask = nil
                }
            }
        } else if !isInside && appState.isExpanded && !appState.isPinnedOpen {
            hoverExpandTask?.cancel()
            hoverExpandTask = nil
            if hoverCollapseTask == nil {
                hoverCollapseTask = Task {
                    try? await Task.sleep(nanoseconds: 380_000_000)
                    if !Task.isCancelled && !self.appState.isPinnedOpen {
                        self.appState.setExpanded(false)
                    }
                    self.hoverCollapseTask = nil
                }
            }
        } else if isInside {
            hoverCollapseTask?.cancel()
            hoverCollapseTask = nil
        } else {
            hoverExpandTask?.cancel()
            hoverExpandTask = nil
        }
    }
}
