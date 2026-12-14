import AppKit
import SwiftUI

public enum FloatingLyricsLayout {
    public static let defaultSize = CGSize(width: 400, height: 54)

    // Positions the floating lyrics strictly below the physical camera notch (or expanded notch drawer)
    public static func frame(
        screenFrame: CGRect,
        metrics: HardwareNotchMetrics,
        isMainExpanded: Bool,
        isMainTopDocked: Bool,
        mainExpandedSize: CGSize,
        lyricsSize: CGSize = defaultSize
    ) -> CGRect {
        let gap: CGFloat = 6
        let topReservation: CGFloat
        if isMainExpanded && isMainTopDocked {
            topReservation = mainExpandedSize.height + gap
        } else if metrics.hasPhysicalNotch {
            topReservation = metrics.physicalNotchHeight + gap
        } else {
            topReservation = 38 + gap
        }

        let originX = round(screenFrame.midX - lyricsSize.width / 2.0)
        let originY = round(screenFrame.maxY - topReservation - lyricsSize.height)
        return CGRect(origin: CGPoint(x: originX, y: originY), size: lyricsSize)
    }
}

@MainActor
public final class FloatingLyricsController {
    private let panel: NSPanel
    private let appState: AppState

    public init(appState: AppState) {
        self.appState = appState
        self.panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: FloatingLyricsLayout.defaultSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        configurePanel()
    }

    public func syncVisibilityAndPosition() {
        panel.sharingType = appState.settings.hideFromScreenRecording ? .none : .readOnly
        panel.hasShadow = appState.settings.enableWindowShadow

        // Show floating below-notch lyrics only when lyrics toggle is ON AND cursor has left the main notch
        let shouldShow = appState.isFloatingLyricsEnabled
            && !appState.isExpanded
            && !appState.isHiddenForFullscreen
            && !appState.mediaService.track.title.isEmpty

        guard shouldShow else {
            if panel.isVisible {
                panel.orderOut(nil)
            }
            return
        }

        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let metrics = HardwareNotchMetrics.measure(for: screen, wingWidthCm: appState.settings.wingWidthCm)
        let targetFrame = FloatingLyricsLayout.frame(
            screenFrame: screen.frame,
            metrics: metrics,
            isMainExpanded: appState.isExpanded,
            isMainTopDocked: appState.settings.notchPosition.isDockedToTopEdge,
            mainExpandedSize: appState.selectedTab.compactExpandedSize
        )

        let wasVisible = panel.isVisible
        if !wasVisible {
            panel.setFrame(targetFrame, display: true)
            panel.orderFrontRegardless()
        } else if panel.frame != targetFrame {
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.20
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    panel.animator().setFrame(targetFrame, display: true)
                }
            } else {
                panel.setFrame(targetFrame, display: true)
            }
        }
    }

    private func configurePanel() {
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = appState.settings.enableWindowShadow
        panel.sharingType = appState.settings.hideFromScreenRecording ? .none : .readOnly
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true

        let rootView = FloatingLyricsView(appState: appState, media: appState.mediaService)
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = panel.contentView?.bounds ?? .zero
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
    }
}
