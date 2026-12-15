import AppKit
import SwiftUI

public final class HydraNotchPanel: NSPanel {
    public var allowKeyFocus: Bool = false

    public override var canBecomeKey: Bool { allowKeyFocus }
    public override var canBecomeMain: Bool { false }
}

@MainActor
public final class NotchPanelController: NSObject {
    private let panel: HydraNotchPanel
    private let appState: AppState
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var panelKeyObserver: NSObjectProtocol?
    private var panelWasKey = false
    private var lastHoverEvalTime: TimeInterval = 0
    private var hoverExpandTask: Task<Void, Never>?
    private var hoverCollapseTask: Task<Void, Never>?
    private var isDragging = false
    private var isSystemDragHovering = false

    public static let collapsedIslandSize = CGSize(width: 245, height: 34)

    public init(appState: AppState) {
        self.appState = appState
        self.panel = HydraNotchPanel(
            contentRect: NSRect(origin: .zero, size: appState.hardwareMetrics.collapsedDockedSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()
        configurePanel()
        setupMouseMonitor()
    }

    deinit {
        if let obs = panelKeyObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let gm = globalMouseMonitor { NSEvent.removeMonitor(gm) }
        if let lm = localMouseMonitor { NSEvent.removeMonitor(lm) }
    }

    public func show() {
        appState.refreshHardwareMetrics()
        updateGeometry(animated: false)
        panel.orderFrontRegardless()
    }

    public func updateGeometry(animated: Bool = true) {
        panel.sharingType = appState.settings.hideFromScreenRecording ? .none : .readOnly
        panel.hasShadow = appState.settings.enableWindowShadow

        if appState.isHiddenForFullscreen {
            releaseKeyFocusIfHeld(reorderVisible: false)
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

        // Only tabs with TextFields may accept key focus on direct click; never steal focus on hover
        let shouldAllowKey = appState.isExpanded && appState.selectedTab.needsKeyboardInput
        if !shouldAllowKey {
            releaseKeyFocusIfHeld(reorderVisible: true)
        }
        panel.allowKeyFocus = shouldAllowKey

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
    }

    private func releaseKeyFocusIfHeld(reorderVisible: Bool) {
        let heldKey = panel.isKeyWindow || panelWasKey
        panel.allowKeyFocus = false
        panel.makeFirstResponder(nil)
        guard heldKey else { return }
        panelWasKey = false
        // Ordering out briefly forces WindowServer to relinquish key-window routing on borderless panels
        panel.orderOut(nil)
        if reorderVisible && !appState.isHiddenForFullscreen {
            panel.orderFrontRegardless()
        }
        appState.restoreExternalFocus()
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
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .statusBar + 1
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = appState.settings.enableWindowShadow
        panel.sharingType = appState.settings.hideFromScreenRecording ? .none : .readOnly
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false

        panelKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.panelWasKey = true
            }
        }

        let rootView = NotchRootView(
            appState: appState,
            onDragChanged: { [weak self] delta, ended in
                self?.handleDragDelta(delta, ended: ended)
            }
        )
        let hosting = NSHostingView(rootView: rootView)
        let dropContainer = NotchDropContainerNSView(
            panel: panel,
            hostingView: hosting,
            isInternalDragActive: { [weak self] in
                self?.appState.clipboardShelfService.isDraggingOut ?? false
            },
            onDragEnteredOrUpdated: { [weak self] in
                self?.handleSystemDragActive(true)
            },
            onDragExited: { [weak self] in
                self?.handleSystemDragActive(false)
            },
            onFilesDropped: { [weak self] urls in
                guard let self = self else { return }
                self.appState.clipboardShelfService.addShelfURLs(urls)
                self.handleSystemDragActive(false)
            }
        )
        dropContainer.frame = panel.contentView?.bounds ?? .zero
        dropContainer.autoresizingMask = [.width, .height]
        panel.contentView = dropContainer
    }

    private func handleSystemDragActive(_ active: Bool) {
        if active {
            isSystemDragHovering = true
            hoverCollapseTask?.cancel()
            hoverCollapseTask = nil
            appState.openBoardForDrop()
        } else {
            let insidePanel = panel.frame.insetBy(dx: -6, dy: -6).contains(NSEvent.mouseLocation)
            if !insidePanel {
                isSystemDragHovering = false
                evaluateHover()
            } else {
                isSystemDragHovering = false
            }
        }
    }

    // Event-driven mouse monitors avoid 12.5 Hz idle wakeups when the pointer is stationary
    private func setupMouseMonitor() {
        if let gm = globalMouseMonitor { NSEvent.removeMonitor(gm) }
        if let lm = localMouseMonitor { NSEvent.removeMonitor(lm) }

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateHoverThrottled()
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            Task { @MainActor in
                self?.evaluateHoverThrottled()
            }
            return event
        }
    }

    private func evaluateHoverThrottled() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastHoverEvalTime >= 0.04 else { return }
        lastHoverEvalTime = now
        evaluateHover()
    }

    private func evaluateHover() {
        guard !isDragging,
              !isSystemDragHovering,
              !appState.clipboardShelfService.isDropTargetActive,
              !appState.clipboardShelfService.isDraggingOut,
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

private final class NotchDropContainerNSView: NSView {
    private weak var ownerPanel: NSPanel?
    private let hostingView: NSView
    private let isInternalDragActive: () -> Bool
    private let onDragEnteredOrUpdated: () -> Void
    private let onDragExited: () -> Void
    private let onFilesDropped: ([URL]) -> Void

    init(
        panel: NSPanel,
        hostingView: NSView,
        isInternalDragActive: @escaping () -> Bool,
        onDragEnteredOrUpdated: @escaping () -> Void,
        onDragExited: @escaping () -> Void,
        onFilesDropped: @escaping ([URL]) -> Void
    ) {
        self.ownerPanel = panel
        self.hostingView = hostingView
        self.isInternalDragActive = isInternalDragActive
        self.onDragEnteredOrUpdated = onDragEnteredOrUpdated
        self.onDragExited = onDragExited
        self.onFilesDropped = onFilesDropped
        super.init(frame: .zero)

        hostingView.frame = bounds
        hostingView.autoresizingMask = [.width, .height]
        addSubview(hostingView)
        registerForDraggedTypes(ShelfPasteboardHelper.supportedFileTypes)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func isExternalFileDrag(_ sender: NSDraggingInfo) -> Bool {
        if isInternalDragActive() { return false }
        if let srcView = sender.draggingSource as? NSView, let p = ownerPanel, srcView.window === p {
            return false
        }
        return ShelfPasteboardHelper.hasFileURLs(in: sender.draggingPasteboard)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard isExternalFileDrag(sender) else { return [] }
        DispatchQueue.main.async {
            self.onDragEnteredOrUpdated()
        }
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard isExternalFileDrag(sender) else { return [] }
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        DispatchQueue.main.async {
            self.onDragExited()
        }
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        isExternalFileDrag(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard isExternalFileDrag(sender) else { return false }
        let urls = ShelfPasteboardHelper.extractFileURLs(from: sender.draggingPasteboard)
        DispatchQueue.main.async {
            if !urls.isEmpty {
                self.onFilesDropped(urls)
            } else {
                self.onDragExited()
            }
        }
        return !urls.isEmpty
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        DispatchQueue.main.async {
            self.onDragExited()
        }
    }
}
