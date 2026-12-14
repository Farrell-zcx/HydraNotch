import AppKit
import Foundation

public enum FullscreenDetector {
    public static func isFrontAppFullscreen(excludingSelfBundleID: String? = Bundle.main.bundleIdentifier) -> Bool {
        guard let screen = NSScreen.main else { return false }
        let screenFrame = screen.frame
        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return false }
        if frontApp.bundleIdentifier == excludingSelfBundleID {
            return false
        }
        let frontPID = frontApp.processIdentifier
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for info in infoList {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  pid == frontPID,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }
            // Fullscreen apps match the display width and height closely
            if abs(rect.width - screenFrame.width) < 4 && abs(rect.height - screenFrame.height) < 4 {
                return true
            }
        }
        return false
    }
}
