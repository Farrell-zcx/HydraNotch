import AppKit
import CoreGraphics
import Foundation

public enum MediaBackendKind: String, Equatable, Sendable {
    case externalMediaControl = "media-control"
    case bundledMediaRemote = "MediaRemote Bridge (Standalone)"
    case nativeAppleScript = "Native Fallback (AppleScript / Window)"
    case coreAudioOnly = "CoreAudio Process"
}

public enum MediaFallbackProvider {
    nonisolated public static func bundledBridgePaths() -> (script: String, dylib: String)? {
        let fm = FileManager.default
        var candidates: [(String, String)] = []

        if let resURL = Bundle.main.resourceURL {
            candidates.append((
                resURL.appendingPathComponent("mediaremote_bridge.pl").path,
                resURL.appendingPathComponent("libHydraMediaRemoteBridge.dylib").path
            ))
        }

        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        candidates.append((
            cwd.appendingPathComponent("Resources/mediaremote_bridge.pl").path,
            cwd.appendingPathComponent("dist/HydraNotch.app/Contents/Resources/libHydraMediaRemoteBridge.dylib").path
        ))
        candidates.append((
            cwd.appendingPathComponent("Resources/mediaremote_bridge.pl").path,
            cwd.appendingPathComponent(".build/libHydraMediaRemoteBridge.dylib").path
        ))

        for (script, dylib) in candidates {
            if fm.fileExists(atPath: script) && fm.fileExists(atPath: dylib) {
                return (script, dylib)
            }
        }
        return nil
    }

    nonisolated public static func runBundledBridge(action: String, arg: String? = nil) -> Data? {
        guard let paths = bundledBridgePaths(),
              FileManager.default.isExecutableFile(atPath: "/usr/bin/perl") else {
            return nil
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        proc.arguments = [paths.script, paths.dylib]
        var env = ProcessInfo.processInfo.environment
        env["HYDRA_MR_ACTION"] = action
        if let arg = arg {
            env["HYDRA_MR_ARG"] = arg
        }
        proc.environment = env
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            return data.isEmpty ? nil : data
        } catch {
            return nil
        }
    }

    nonisolated public static func makeBundledStreamProcess() -> (Process, Pipe)? {
        guard let paths = bundledBridgePaths(),
              FileManager.default.isExecutableFile(atPath: "/usr/bin/perl") else {
            return nil
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        proc.arguments = [paths.script, paths.dylib]
        var env = ProcessInfo.processInfo.environment
        env["HYDRA_MR_ACTION"] = "stream"
        proc.environment = env
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        return (proc, pipe)
    }

    nonisolated public static func queryAppleMusicFallback() -> MediaTrackInfo? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else {
            return nil
        }
        let script = """
        tell application "Music"
            set st to player state as string
            if st is "stopped" then return ""
            return st & "||" & (name of current track) & "||" & (artist of current track) & "||" & (album of current track) & "||" & (player position as string) & "||" & (duration of current track as string)
        end tell
        """
        guard let raw = runAppleScript(script), !raw.isEmpty else { return nil }
        return parseAppleScriptTrack(raw: raw, sourceName: "Apple Music", bundleID: "com.apple.Music", durationIsMs: false)
    }

    nonisolated public static func querySpotifyFallback() -> MediaTrackInfo? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty else {
            return nil
        }
        let script = """
        tell application "Spotify"
            set st to player state as string
            if st is "stopped" then return ""
            return st & "||" & (name of current track) & "||" & (artist of current track) & "||" & (album of current track) & "||" & (player position as string) & "||" & (duration of current track as string) & "||" & (artwork url of current track)
        end tell
        """
        guard let raw = runAppleScript(script), !raw.isEmpty else { return nil }
        return parseAppleScriptTrack(raw: raw, sourceName: "Spotify", bundleID: "com.spotify.client", durationIsMs: true)
    }

    nonisolated public static func parseAppleScriptTrack(
        raw: String,
        sourceName: String,
        bundleID: String,
        durationIsMs: Bool
    ) -> MediaTrackInfo? {
        let parts = raw.components(separatedBy: "||")
        guard parts.count >= 6 else { return nil }
        let title = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let pos = Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0
        let rawDur = Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 0
        let duration = durationIsMs ? (rawDur / 1000.0) : rawDur
        let artURL = parts.count >= 7 ? parts[6].trimmingCharacters(in: .whitespacesAndNewlines) : nil
        return MediaTrackInfo(
            sourceName: sourceName,
            bundleIdentifier: bundleID,
            title: title,
            artist: parts[2].trimmingCharacters(in: .whitespacesAndNewlines),
            album: parts[3].trimmingCharacters(in: .whitespacesAndNewlines),
            isPlaying: parts[0].lowercased() == "playing",
            positionSeconds: max(0, pos),
            durationSeconds: max(0, duration),
            artworkURL: (artURL?.isEmpty == false) ? artURL : nil,
            artworkData: nil,
            canSeek: duration > 1
        )
    }

    nonisolated public static func queryBrowserFallback(runningAudio: [ActiveAudioProcess]) -> MediaTrackInfo? {
        for proc in runningAudio where proc.isRunningOutput {
            switch proc.bundleIdentifier {
            case "com.apple.Safari":
                let script = """
                tell application "Safari"
                    if (count of windows) > 0 then
                        return name of current tab of front window
                    end if
                end tell
                """
                if let title = runAppleScript(script),
                   let parsed = parseBrowserWindowTitle(title, sourceName: "Safari", bundleID: proc.bundleIdentifier) {
                    return parsed
                }
            case "com.google.Chrome":
                let script = """
                tell application "Google Chrome"
                    if (count of windows) > 0 then
                        return title of active tab of front window
                    end if
                end tell
                """
                if let title = runAppleScript(script),
                   let parsed = parseBrowserWindowTitle(title, sourceName: "Chrome", bundleID: proc.bundleIdentifier) {
                    return parsed
                }
            case "com.brave.Browser":
                let script = """
                tell application "Brave Browser"
                    if (count of windows) > 0 then
                        return title of active tab of front window
                    end if
                end tell
                """
                if let title = runAppleScript(script),
                   let parsed = parseBrowserWindowTitle(title, sourceName: "Brave", bundleID: proc.bundleIdentifier) {
                    return parsed
                }
            case "company.thebrowser.Browser":
                let script = """
                tell application "Arc"
                    if (count of windows) > 0 then
                        return title of active tab of front window
                    end if
                end tell
                """
                if let title = runAppleScript(script),
                   let parsed = parseBrowserWindowTitle(title, sourceName: "Arc", bundleID: proc.bundleIdentifier) {
                    return parsed
                }
            case "app.zen-browser.zen", "io.github.zen-browser.zen", "org.mozilla.firefox":
                if let winTitle = queryWindowTitle(forPID: proc.id),
                   let parsed = parseBrowserWindowTitle(winTitle, sourceName: proc.name, bundleID: proc.bundleIdentifier) {
                    return parsed
                }
            default:
                continue
            }
        }
        return nil
    }

    nonisolated public static func parseBrowserWindowTitle(
        _ rawTitle: String,
        sourceName: String,
        bundleID: String
    ) -> MediaTrackInfo? {
        var cleaned = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        let suffixes = [
            " - YouTube Music",
            " - YouTube",
            " - Zen Browser",
            " - Mozilla Firefox",
            " - Brave",
            " - Google Chrome",
            " - Safari",
            " - SoundCloud",
            " - Spotify",
            " | Spotify"
        ]
        var changed = true
        while changed {
            changed = false
            for suf in suffixes {
                if cleaned.lowercased().hasSuffix(suf.lowercased()) && cleaned.count > suf.count + 1 {
                    cleaned = String(cleaned.dropLast(suf.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                    changed = true
                }
            }
        }
        // Strip leading notification count like "(2) Song Name"
        if cleaned.hasPrefix("("), let closeIdx = cleaned.firstIndex(of: ")") {
            let inside = cleaned[cleaned.index(after: cleaned.startIndex)..<closeIdx]
            if !inside.isEmpty && inside.allSatisfy(\.isNumber) {
                cleaned = String(cleaned[cleaned.index(after: closeIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        let genericTitles = ["zen browser", "firefox", "safari", "brave", "google chrome", "new tab", "youtube", "youtube music"]
        if cleaned.isEmpty || genericTitles.contains(cleaned.lowercased()) {
            return nil
        }

        var artist = sourceName
        var title = cleaned
        for sep in [" - ", " \u{2013} ", " \u{2014} "] {
            if let range = cleaned.range(of: sep) {
                let left = String(cleaned[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let right = String(cleaned[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !left.isEmpty && !right.isEmpty {
                    artist = left
                    title = right
                    break
                }
            }
        }

        return MediaTrackInfo(
            sourceName: sourceName,
            bundleIdentifier: bundleID,
            title: title,
            artist: artist,
            album: "",
            isPlaying: true,
            positionSeconds: 0,
            durationSeconds: 0,
            artworkURL: nil,
            artworkData: nil,
            canSeek: false
        )
    }

    nonisolated public static func sendAppleScriptCommand(bundleID: String, command: String, seekSeconds: Double? = nil) -> Bool {
        let appName: String
        switch bundleID {
        case "com.spotify.client": appName = "Spotify"
        case "com.apple.Music": appName = "Music"
        default: return false
        }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
            return false
        }
        let script: String
        switch command {
        case "toggle":
            script = "tell application \"\(appName)\" to playpause"
        case "next":
            script = "tell application \"\(appName)\" to next track"
        case "previous":
            script = "tell application \"\(appName)\" to previous track"
        case "seek":
            guard let sec = seekSeconds else { return false }
            script = String(format: "tell application \"%@\" to set player position to %.2f", appName, max(0, sec))
        default:
            return false
        }
        return runAppleScript(script) != nil
    }

    nonisolated private static func queryWindowTitle(forPID pid: pid_t) -> String? {
        guard let infoList = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        for info in infoList {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t,
                  ownerPID == pid,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let name = info[kCGWindowName as String] as? String else {
                continue
            }
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return nil
    }

    nonisolated private static func runAppleScript(_ source: String) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-e", source]
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }
}
