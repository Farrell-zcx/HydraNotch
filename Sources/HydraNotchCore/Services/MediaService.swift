import AppKit
import Combine
import CoreAudio
import Foundation

public enum LyricsParser {
    private static let pattern = try! NSRegularExpression(pattern: #"\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]\s*(.*)"#)

    public static func parse(lrc: String) -> [LyricLine] {
        var result: [LyricLine] = []
        for rawLine in lrc.components(separatedBy: .newlines) {
            let nsLine = rawLine as NSString
            let range = NSRange(location: 0, length: nsLine.length)
            guard let match = pattern.firstMatch(in: rawLine, range: range), match.numberOfRanges >= 5 else {
                continue
            }
            let minStr = nsLine.substring(with: match.range(at: 1))
            let secStr = nsLine.substring(with: match.range(at: 2))
            let fracRange = match.range(at: 3)
            let text = nsLine.substring(with: match.range(at: 4)).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, let minutes = Double(minStr), let seconds = Double(secStr) else {
                continue
            }
            var fraction = 0.0
            if fracRange.location != NSNotFound {
                let fracStr = nsLine.substring(with: fracRange)
                if let val = Double(fracStr) {
                    fraction = fracStr.count == 3 ? val / 1000.0 : val / 100.0
                }
            }
            result.append(LyricLine(timeSeconds: minutes * 60.0 + seconds + fraction, text: text))
        }
        return result.sorted { $0.timeSeconds < $1.timeSeconds }
    }

    public static func activeIndex(in lines: [LyricLine], at positionSeconds: Double) -> Int? {
        guard !lines.isEmpty else { return nil }
        var current: Int?
        for (idx, line) in lines.enumerated() {
            if line.timeSeconds <= positionSeconds + 0.35 {
                current = idx
            } else {
                break
            }
        }
        return current
    }
}

public struct LyricsQueryCandidate: Equatable, Sendable {
    public let artist: String
    public let track: String

    public init(artist: String, track: String) {
        self.artist = artist
        self.track = track
    }
}

public enum LyricsQuerySanitizer {
    private static let bracketRegex = try! NSRegularExpression(
        pattern: #"(\([^)]*\)|\[[^\]]*\]|【[^】]*】|\{[^}]*\})"#,
        options: []
    )
    private static let featRegex = try! NSRegularExpression(
        pattern: #"\s+(?:feat\.?|ft\.?|featuring)\s+.*$"#,
        options: [.caseInsensitive]
    )
    private static let suffixRegex = try! NSRegularExpression(
        pattern: #"\s*-\s*(?:remastered(?:\s+\d{4})?|single|radio edit|acoustic|live|explicit|youtube(?:\s+music)?|official.*)$"#,
        options: [.caseInsensitive]
    )
    private static let multiSpaceRegex = try! NSRegularExpression(pattern: #"\s+"#)

    nonisolated public static func cleanText(_ raw: String) -> String {
        var s = raw
        if let pipeRange = s.range(of: "|") {
            s = String(s[..<pipeRange.lowerBound])
        }
        let fullRange1 = NSRange(location: 0, length: (s as NSString).length)
        s = bracketRegex.stringByReplacingMatches(in: s, range: fullRange1, withTemplate: " ")
        let fullRange2 = NSRange(location: 0, length: (s as NSString).length)
        s = suffixRegex.stringByReplacingMatches(in: s, range: fullRange2, withTemplate: "")
        let fullRange3 = NSRange(location: 0, length: (s as NSString).length)
        s = featRegex.stringByReplacingMatches(in: s, range: fullRange3, withTemplate: "")
        let fullRange4 = NSRange(location: 0, length: (s as NSString).length)
        s = multiSpaceRegex.stringByReplacingMatches(in: s, range: fullRange4, withTemplate: " ")
        return s.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'")))
    }

    nonisolated public static func cleanArtist(_ raw: String) -> String {
        var s = cleanText(raw)
        let suffixes = [" - Topic", " VEVO", "VEVO", " Official", " Music"]
        for suf in suffixes {
            if s.lowercased().hasSuffix(suf.lowercased()) && s.count > suf.count + 2 {
                s = String(s.dropLast(suf.count))
            }
        }
        // Take primary artist if Spotify lists "Artist A, Artist B"
        if let comma = s.firstIndex(of: ",") {
            let primary = String(s[..<comma]).trimmingCharacters(in: .whitespaces)
            if primary.count >= 2 { s = primary }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated public static func buildCandidates(rawTitle: String, rawArtist: String) -> [LyricsQueryCandidate] {
        var out: [LyricsQueryCandidate] = []
        let cleanedTitle = cleanText(rawTitle)
        let cleanedArtist = cleanArtist(rawArtist)

        func addUnique(_ artist: String, _ track: String) {
            let a = artist.trimmingCharacters(in: .whitespacesAndNewlines)
            let t = track.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return }
            let cand = LyricsQueryCandidate(artist: a, track: t)
            if !out.contains(cand) {
                out.append(cand)
            }
        }

        // YouTube commonly packs "Artist - Song (Lyrics)" into title while artist is the uploader channel
        let separators = [" - ", " \u{2013} ", " \u{2014} ", " : "]
        for sep in separators {
            if let range = cleanedTitle.range(of: sep) {
                let left = cleanText(String(cleanedTitle[..<range.lowerBound]))
                let right = cleanText(String(cleanedTitle[range.upperBound...]))
                if !left.isEmpty && !right.isEmpty {
                    addUnique(left, right)
                    addUnique(right, left)
                    break
                }
            }
        }

        // Standard Spotify / Apple Music (artist + cleaned title)
        if !cleanedArtist.isEmpty {
            addUnique(cleanedArtist, cleanedTitle)
        }
        if !rawArtist.trimmingCharacters(in: .whitespaces).isEmpty {
            addUnique(rawArtist.trimmingCharacters(in: .whitespaces), cleanedTitle)
        }
        addUnique("", cleanedTitle)
        return out
    }

    nonisolated public static func selectBestLRCLIBItem(
        from items: [[String: Any]],
        preferredTrack: String,
        preferredArtist: String,
        duration: Double
    ) -> [String: Any]? {
        let trackNeedle = preferredTrack.lowercased()
        let artistNeedle = preferredArtist.lowercased()
        var bestItem: [String: Any]?
        var bestScore = Int.min

        for item in items {
            let synced = (item["syncedLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let plain = (item["plainLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let instrumental = (item["instrumental"] as? Bool) ?? false
            if synced.isEmpty && plain.isEmpty { continue }

            var score = 0
            if !synced.isEmpty { score += 120 }
            if !plain.isEmpty { score += 30 }
            if instrumental { score -= 200 }

            let itemTrack = ((item["trackName"] as? String) ?? "").lowercased()
            let itemArtist = ((item["artistName"] as? String) ?? "").lowercased()

            if !trackNeedle.isEmpty {
                if itemTrack == trackNeedle { score += 50 }
                else if itemTrack.contains(trackNeedle) || trackNeedle.contains(itemTrack) { score += 28 }
            }
            if !artistNeedle.isEmpty {
                if itemArtist == artistNeedle { score += 45 }
                else if itemArtist.contains(artistNeedle) || artistNeedle.contains(itemArtist) { score += 24 }
            }
            if duration > 1, let itemDur = item["duration"] as? Double, itemDur > 1 {
                let diff = abs(itemDur - duration)
                if diff <= 3.0 { score += 35 }
                else if diff <= 8.0 { score += 18 }
                else if diff > 35.0 { score -= 20 }
            }

            if score > bestScore {
                bestScore = score
                bestItem = item
            }
        }
        return bestItem
    }
}

private final class StreamLineBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func appendAndPopLines(_ chunk: Data) -> [Data] {
        lock.lock()
        defer { lock.unlock() }
        data.append(chunk)
        var lines: [Data] = []
        while let range = data.firstRange(of: Data([0x0A])) {
            lines.append(data.subdata(in: 0..<range.lowerBound))
            data.removeSubrange(0...range.lowerBound)
        }
        return lines
    }
}

public enum LyricsStatus: Equatable {
    case idle
    case loading
    case loaded
    case empty(String)
    case error(String)
}

@MainActor
public final class MediaService: ObservableObject {
    @Published public var track: MediaTrackInfo = .empty
    @Published public var artworkImage: NSImage?
    @Published public var lyrics: [LyricLine] = []
    @Published public var plainLyrics: [String] = []
    @Published public var lyricsStatus: LyricsStatus = .idle
    @Published public var activeLyricIndex: Int?
    @Published public var activeAudioApps: [ActiveAudioProcess] = []

    private var timer: Timer?
    private var streamProcess: Process?
    private var lastTrackSignature: String = ""
    private var lastArtworkHash: Int = 0
    private var activeLyricsRequestID: UUID?
    private var isPolling = false
    private let workQueue = DispatchQueue(label: "com.hydranotch.media", qos: .utility)

    nonisolated private static let mediaControlPaths = [
        "/opt/homebrew/bin/media-control",
        "/usr/local/bin/media-control"
    ]

    public init() {}

    public func start() {
        refreshNow()
        startStreamIfAvailable()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        streamProcess?.terminate()
        streamProcess = nil
    }

    private func tick() {
        if track.isPlaying && track.durationSeconds > 0 {
            track.positionSeconds = min(track.durationSeconds, track.positionSeconds + 1.0)
            activeLyricIndex = LyricsParser.activeIndex(in: lyrics, at: track.positionSeconds)
        }
        refreshNow()
    }

    public func refreshNow() {
        guard !isPolling else { return }
        isPolling = true
        workQueue.async { [weak self] in
            let runningAudio = Self.queryActiveAudioProcesses()
            let detected = Self.pollUniversalMedia(runningAudio: runningAudio)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isPolling = false
                self.activeAudioApps = runningAudio
                self.applyTrack(detected)
            }
        }
    }

    public func togglePlayPause() {
        workQueue.async {
            if let bin = Self.mediaControlBinary() {
                Self.runProcess(bin, args: ["toggle-play-pause"])
            } else {
                Self.sendSystemMediaKey(16)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.refreshNow()
            }
        }
    }

    public func nextTrack() {
        workQueue.async {
            if let bin = Self.mediaControlBinary() {
                Self.runProcess(bin, args: ["next-track"])
            } else {
                Self.sendSystemMediaKey(17)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.refreshNow()
            }
        }
    }

    public func previousTrack() {
        workQueue.async {
            if let bin = Self.mediaControlBinary() {
                Self.runProcess(bin, args: ["previous-track"])
            } else {
                Self.sendSystemMediaKey(18)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.refreshNow()
            }
        }
    }

    public func seek(to seconds: Double) {
        let clamped = max(0, min(track.durationSeconds, seconds))
        track.positionSeconds = clamped
        activeLyricIndex = LyricsParser.activeIndex(in: lyrics, at: clamped)
        workQueue.async {
            if let bin = Self.mediaControlBinary() {
                Self.runProcess(bin, args: ["seek", String(format: "%.2f", clamped)])
            }
        }
    }

    public func retryLyrics() {
        guard !track.title.isEmpty else { return }
        fetchLyrics(title: track.title, artist: track.artist, duration: track.durationSeconds)
    }

    // Real-time Now Playing event stream for immediate updates from Zen, Brave, Safari, Spotify, and Music
    private func startStreamIfAvailable() {
        guard streamProcess == nil, let bin = Self.mediaControlBinary() else { return }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: bin)
        proc.arguments = ["stream", "--no-diff"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()

        let lineBuffer = StreamLineBuffer()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            for lineData in lineBuffer.appendAndPopLines(chunk) {
                if let parsed = Self.parseMediaControlJSON(lineData, isStreamWrapper: true) {
                    DispatchQueue.main.async {
                        self?.applyTrack(parsed)
                    }
                }
            }
        }

        do {
            try proc.run()
            streamProcess = proc
        } catch {
            streamProcess = nil
        }
    }

    private func applyTrack(_ info: MediaTrackInfo) {
        track = info
        activeLyricIndex = LyricsParser.activeIndex(in: lyrics, at: info.positionSeconds)

        if let data = info.artworkData, !data.isEmpty {
            let hash = data.hashValue
            if hash != lastArtworkHash, let img = NSImage(data: data) {
                lastArtworkHash = hash
                artworkImage = img
            }
        }

        let signature = "\(info.bundleIdentifier)|\(info.title)|\(info.artist)"
        if signature != lastTrackSignature {
            lastTrackSignature = signature
            lyrics = []
            plainLyrics = []
            activeLyricIndex = nil
            if info.title.isEmpty {
                activeLyricsRequestID = nil
                artworkImage = nil
                lastArtworkHash = 0
                lyricsStatus = .idle
            } else {
                fetchLyrics(title: info.title, artist: info.artist, duration: info.durationSeconds)
                if info.artworkData == nil {
                    if let urlStr = info.artworkURL, !urlStr.isEmpty {
                        fetchArtwork(urlString: urlStr)
                    } else {
                        artworkImage = nil
                        fetchArtworkViaITunes(title: info.title, artist: info.artist)
                    }
                }
            }
        }
    }

    private func fetchArtwork(urlString: String) {
        guard let url = URL(string: urlString) else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data, let img = NSImage(data: data) else { return }
            DispatchQueue.main.async {
                self?.artworkImage = img
            }
        }.resume()
    }

    private func fetchArtworkViaITunes(title: String, artist: String) {
        let candidates = LyricsQuerySanitizer.buildCandidates(rawTitle: title, rawArtist: artist)
        let first = candidates.first
        let query = "\(first?.artist ?? "") \(first?.track ?? title)".trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty,
              let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://itunes.apple.com/search?term=\(encoded)&entity=song&limit=1") else {
            return
        }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]],
                  let firstRes = results.first,
                  let art = firstRes["artworkUrl100"] as? String else {
                return
            }
            let hiRes = art.replacingOccurrences(of: "100x100bb", with: "300x300bb")
            DispatchQueue.main.async {
                self?.fetchArtwork(urlString: hiRes)
            }
        }.resume()
    }

    // Multi-stage lyrics resolver supporting YouTube ("Artist - Song (Lyrics)"), Spotify, and Apple Music
    private func fetchLyrics(title: String, artist: String, duration: Double) {
        let reqID = UUID()
        activeLyricsRequestID = reqID
        lyricsStatus = .loading

        let candidates = LyricsQuerySanitizer.buildCandidates(rawTitle: title, rawArtist: artist)
        Task { [weak self] in
            let result = await Self.resolveLyricsAcrossSources(candidates: candidates, duration: duration)
            guard let self = self, self.activeLyricsRequestID == reqID else { return }
            switch result {
            case .synced(let lines):
                self.lyrics = lines
                self.plainLyrics = []
                self.activeLyricIndex = LyricsParser.activeIndex(in: lines, at: self.track.positionSeconds)
                self.lyricsStatus = .loaded
            case .plain(let lines):
                self.lyrics = []
                self.plainLyrics = lines
                self.activeLyricIndex = nil
                self.lyricsStatus = .loaded
            case .empty(let msg):
                self.lyrics = []
                self.plainLyrics = []
                self.lyricsStatus = .empty(msg)
            case .error(let msg):
                self.lyrics = []
                self.plainLyrics = []
                self.lyricsStatus = .error(msg)
            }
        }
    }

    private enum ResolvedLyricsPayload: Sendable {
        case synced([LyricLine])
        case plain([String])
        case empty(String)
        case error(String)
    }

    nonisolated private static func resolveLyricsAcrossSources(
        candidates: [LyricsQueryCandidate],
        duration: Double
    ) async -> ResolvedLyricsPayload {
        guard !candidates.isEmpty else {
            return .empty("Judul lagu kosong.")
        }

        var networkFailed = false
        var bestPlainFallback: [String]?

        // Stage 1: Exact LRCLIB /api/get for every (artist, track) candidate (no strict album/duration mismatch)
        for cand in candidates where !cand.artist.isEmpty && !cand.track.isEmpty {
            var comps = URLComponents(string: "https://lrclib.net/api/get")
            comps?.queryItems = [
                URLQueryItem(name: "track_name", value: cand.track),
                URLQueryItem(name: "artist_name", value: cand.artist)
            ]
            if let url = comps?.url {
                let (data, status, failed) = await fetchData(url: url, timeout: 6)
                if failed { networkFailed = true; continue }
                if status == 200, let data = data,
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if let synced = extractSynced(from: obj) {
                        return .synced(synced)
                    }
                    if bestPlainFallback == nil, let plain = extractPlain(from: obj) {
                        bestPlainFallback = plain
                    }
                }
            }
        }

        // Stage 2: Scored LRCLIB /api/search preferring synced lyrics and duration match
        var searchQueries: [(q: String, track: String, artist: String)] = []
        for cand in candidates {
            let q = cand.artist.isEmpty ? cand.track : "\(cand.artist) \(cand.track)"
            if !searchQueries.contains(where: { $0.q.caseInsensitiveCompare(q) == .orderedSame }) {
                searchQueries.append((q: q, track: cand.track, artist: cand.artist))
            }
        }

        for item in searchQueries.prefix(3) {
            var comps = URLComponents(string: "https://lrclib.net/api/search")
            comps?.queryItems = [URLQueryItem(name: "q", value: item.q)]
            guard let url = comps?.url else { continue }
            let (data, status, failed) = await fetchData(url: url, timeout: 7)
            if failed { networkFailed = true; continue }
            if status == 200, let data = data,
               let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
               let best = LyricsQuerySanitizer.selectBestLRCLIBItem(
                   from: arr,
                   preferredTrack: item.track,
                   preferredArtist: item.artist,
                   duration: duration
               ) {
                if let synced = extractSynced(from: best) {
                    return .synced(synced)
                }
                if bestPlainFallback == nil, let plain = extractPlain(from: best) {
                    bestPlainFallback = plain
                }
            }
        }

        if let plain = bestPlainFallback {
            return .plain(plain)
        }

        // Stage 3: Backup plain lyrics via lyrics.ovh
        for cand in candidates.prefix(2) where !cand.artist.isEmpty && !cand.track.isEmpty {
            if let aEnc = cand.artist.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
               let tEnc = cand.track.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
               let url = URL(string: "https://api.lyrics.ovh/v1/\(aEnc)/\(tEnc)") {
                let (data, status, _) = await fetchData(url: url, timeout: 5)
                if status == 200, let data = data,
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let rawLyrics = obj["lyrics"] as? String {
                    let lines = rawLyrics
                        .components(separatedBy: .newlines)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    if !lines.isEmpty {
                        return .plain(lines)
                    }
                }
            }
        }

        if networkFailed {
            return .error("Gagal menghubungi server lirik. Cek koneksi internet.")
        }
        return .empty("Lirik belum ditemukan untuk lagu ini.")
    }

    nonisolated private static func fetchData(url: URL, timeout: TimeInterval) async -> (Data?, Int, Bool) {
        var req = URLRequest(url: url)
        req.setValue("HydraNotch/1.4 (macOS)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = timeout
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            return (data, code, false)
        } catch {
            return (nil, 0, true)
        }
    }

    nonisolated private static func extractSynced(from obj: [String: Any]) -> [LyricLine]? {
        guard let synced = obj["syncedLyrics"] as? String,
              !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let parsed = LyricsParser.parse(lrc: synced)
        return parsed.isEmpty ? nil : parsed
    }

    nonisolated private static func extractPlain(from obj: [String: Any]) -> [String]? {
        guard let plain = obj["plainLyrics"] as? String,
              !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let lines = plain
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.isEmpty ? nil : lines
    }

    nonisolated private static func mediaControlBinary() -> String? {
        for path in mediaControlPaths where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    nonisolated private static func pollUniversalMedia(runningAudio: [ActiveAudioProcess]) -> MediaTrackInfo {
        let mcTrack: MediaTrackInfo? = {
            if let bin = mediaControlBinary(),
               let data = runProcessData(bin, args: ["get", "--now"]),
               let parsed = parseMediaControlJSON(data, isStreamWrapper: false),
               !parsed.title.isEmpty {
                return parsed
            }
            return nil
        }()

        // If media-control reports a paused track, prefer Spotify if Spotify is actively playing
        if let mc = mcTrack, mc.isPlaying {
            return mc
        }
        if let spotify = querySpotifyFallback(), spotify.isPlaying {
            return spotify
        }
        if let mc = mcTrack {
            return mc
        }
        if let spotify = querySpotifyFallback() {
            return spotify
        }
        if let firstAudio = runningAudio.first(where: { $0.isRunningOutput }) {
            return MediaTrackInfo(
                sourceName: friendlyAppName(bundleID: firstAudio.bundleIdentifier, fallbackName: firstAudio.name),
                bundleIdentifier: firstAudio.bundleIdentifier,
                title: "Audio aktif dari \(firstAudio.name)",
                artist: firstAudio.name,
                album: "",
                isPlaying: true,
                positionSeconds: 0,
                durationSeconds: 0,
                artworkURL: nil,
                artworkData: nil,
                canSeek: false
            )
        }
        return .empty
    }

    nonisolated public static func parseMediaControlJSON(_ data: Data, isStreamWrapper: Bool) -> MediaTrackInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let payload: [String: Any]
        if isStreamWrapper {
            guard let inner = root["payload"] as? [String: Any] else { return nil }
            payload = inner
        } else {
            payload = root
        }

        let title = (payload["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if title.isEmpty { return nil }
        let artist = (payload["artist"] as? String) ?? ""
        let album = (payload["album"] as? String) ?? ""
        let bundleID = (payload["bundleIdentifier"] as? String) ?? ""
        let pid = (payload["processIdentifier"] as? Int32) ?? 0
        let playing = (payload["playing"] as? Bool) ?? ((payload["playbackRate"] as? Double ?? 0) > 0)
        let duration = (payload["duration"] as? Double) ?? 0
        let elapsed = (payload["elapsedTimeNow"] as? Double) ?? (payload["elapsedTime"] as? Double) ?? 0
        var artData: Data?
        if let b64 = payload["artworkData"] as? String, !b64.isEmpty {
            artData = Data(base64Encoded: b64)
        }
        var canSeek = false
        if let cmds = payload["supportedCommands"] as? [[String: Any]] {
            canSeek = cmds.contains { ($0["name"] as? String) == "SeekToPlaybackPosition" && ($0["enabled"] as? Bool) == true }
        }
        let fallbackName = pid > 0 ? (NSRunningApplication(processIdentifier: pid)?.localizedName ?? "") : ""
        let sourceName = friendlyAppName(bundleID: bundleID, fallbackName: fallbackName)

        return MediaTrackInfo(
            sourceName: sourceName,
            bundleIdentifier: bundleID,
            title: title,
            artist: artist,
            album: album,
            isPlaying: playing,
            positionSeconds: elapsed,
            durationSeconds: duration,
            artworkURL: nil,
            artworkData: artData,
            canSeek: canSeek && duration > 1
        )
    }

    nonisolated public static func friendlyAppName(bundleID: String, fallbackName: String = "") -> String {
        switch bundleID {
        case "app.zen-browser.zen", "io.github.zen-browser.zen": return "Zen Browser"
        case "com.brave.Browser": return "Brave"
        case "com.apple.Safari": return "Safari"
        case "com.google.Chrome": return "Chrome"
        case "company.thebrowser.Browser": return "Arc"
        case "com.spotify.client": return "Spotify"
        case "com.apple.Music": return "Apple Music"
        case "org.mozilla.firefox": return "Firefox"
        case "org.videolan.vlc": return "VLC"
        default:
            if !fallbackName.isEmpty { return fallbackName }
            if !bundleID.isEmpty { return bundleID.components(separatedBy: ".").last ?? bundleID }
            return "Media"
        }
    }

    // Discovers all user-facing audio apps registered in CoreAudio (including helper processes grouped under parent app)
    nonisolated public static func queryActiveAudioProcesses() -> [ActiveAudioProcess] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else {
            return []
        }

        let selfPID = ProcessInfo.processInfo.processIdentifier
        let ignoredPrefixes = [
            "com.apple.audiomxd",
            "com.apple.mediaremoted",
            "com.apple.controlcenter",
            "com.apple.cmio.",
            "com.apple.universalaccessd",
            "com.apple.CoreSpeech",
            "com.apple.corespeechd",
            "com.apple.accessibility",
            "com.apple.TelephonyUtilities",
            "com.apple.avconferenced",
            "com.apple.assistantd",
            "com.apple.Siri",
            "com.apple.loginwindow",
            "com.apple.notificationcenterui",
            "com.apple.PowerChime",
            "com.apple.Accessibility",
            "systemsoundserverd",
            "com.farrel.HydraNotch"
        ]

        // Group helper/renderer audio objects under their parent GUI application bundle ID
        var grouped: [String: (pid: pid_t, name: String, bundleID: String, objectIDs: [AudioObjectID], isRunning: Bool)] = [:]

        for objID in ids {
            var pid: pid_t = 0
            var pSize = UInt32(MemoryLayout<pid_t>.size)
            var pAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyPID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            guard AudioObjectGetPropertyData(objID, &pAddr, 0, nil, &pSize, &pid) == noErr,
                  pid > 0, pid != selfPID else {
                continue
            }

            var running: UInt32 = 0
            var rSize = UInt32(MemoryLayout<UInt32>.size)
            var rAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningOutput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = AudioObjectGetPropertyData(objID, &rAddr, 0, nil, &rSize, &running)
            let isRunningOut = running == 1

            var bundleCF: CFString = "" as CFString
            var bSize = UInt32(MemoryLayout<CFString>.size)
            var bAddr = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyBundleID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            _ = withUnsafeMutablePointer(to: &bundleCF) {
                AudioObjectGetPropertyData(objID, &bAddr, 0, nil, &bSize, $0)
            }
            var rawBundle = (bundleCF as String).trimmingCharacters(in: .whitespacesAndNewlines)

            // Resolve parent app for browser helper processes (Chrome/Brave/Edge/Safari WebKit)
            let app = NSRunningApplication(processIdentifier: pid)
            if rawBundle.isEmpty, let b = app?.bundleIdentifier {
                rawBundle = b
            }

            if rawBundle.isEmpty && app == nil { continue }
            if ignoredPrefixes.contains(where: { rawBundle.hasPrefix($0) }) { continue }

            let groupBundle: String
            let displayName: String
            var repPID = pid

            if rawBundle.hasPrefix("com.apple.WebKit") {
                if let safari = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").first {
                    groupBundle = "com.apple.Safari"
                    displayName = "Safari"
                    repPID = safari.processIdentifier
                } else {
                    continue
                }
            } else if rawBundle.contains(".helper") {
                let baseBundle = rawBundle.components(separatedBy: ".helper").first ?? rawBundle
                groupBundle = baseBundle
                if let parentApp = NSRunningApplication.runningApplications(withBundleIdentifier: baseBundle).first {
                    repPID = parentApp.processIdentifier
                    displayName = friendlyAppName(bundleID: baseBundle, fallbackName: parentApp.localizedName ?? "")
                } else {
                    displayName = friendlyAppName(bundleID: baseBundle, fallbackName: app?.localizedName ?? "")
                }
            } else {
                // Only include regular user applications (or actively playing non-system processes)
                let isRegularApp = (app?.activationPolicy == .regular)
                if !isRegularApp && !isRunningOut { continue }
                groupBundle = rawBundle.isEmpty ? "pid.\(pid)" : rawBundle
                let rawName = (app?.localizedName ?? "").trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{200E}\u{200F}")))
                displayName = friendlyAppName(bundleID: groupBundle, fallbackName: rawName)
            }

            if var existing = grouped[groupBundle] {
                if !existing.objectIDs.contains(objID) {
                    existing.objectIDs.append(objID)
                }
                existing.isRunning = existing.isRunning || isRunningOut
                grouped[groupBundle] = existing
            } else {
                grouped[groupBundle] = (pid: repPID, name: displayName, bundleID: groupBundle, objectIDs: [objID], isRunning: isRunningOut)
            }
        }

        return grouped.values
            .map {
                ActiveAudioProcess(
                    id: $0.pid,
                    name: $0.name,
                    bundleIdentifier: $0.bundleID,
                    audioObjectIDs: $0.objectIDs,
                    isRunningOutput: $0.isRunning
                )
            }
            .sorted { a, b in
                if a.isRunningOutput != b.isRunningOutput { return a.isRunningOutput && !b.isRunningOutput }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
    }

    nonisolated private static func querySpotifyFallback() -> MediaTrackInfo? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty else {
            return nil
        }
        let script = """
        tell application "Spotify"
            set st to player state as string
            if st is "stopped" then return ""
            return st & "||" & (name of current track) & "||" & (artist of current track) & "||" & (album of current track) & "||" & (player position as string) & "||" & (((duration of current track) / 1000.0) as string) & "||" & (artwork url of current track)
        end tell
        """
        guard let data = runProcessData("/usr/bin/osascript", args: ["-e", script]),
              let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        let parts = raw.components(separatedBy: "||")
        guard parts.count >= 7 else { return nil }
        return MediaTrackInfo(
            sourceName: "Spotify",
            bundleIdentifier: "com.spotify.client",
            title: parts[1],
            artist: parts[2],
            album: parts[3],
            isPlaying: parts[0] == "playing",
            positionSeconds: Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0,
            durationSeconds: Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 0,
            artworkURL: parts[6],
            artworkData: nil,
            canSeek: true
        )
    }

    @discardableResult
    nonisolated private static func runProcess(_ path: String, args: [String]) -> Bool {
        runProcessData(path, args: args) != nil
    }

    nonisolated private static func runProcessData(_ path: String, args: [String]) -> Data? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let out = Pipe()
        proc.standardOutput = out
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            return out.fileHandleForReading.readDataToEndOfFile()
        } catch {
            return nil
        }
    }

    nonisolated private static func sendSystemMediaKey(_ keyType: Int32) {
        func post(down: Bool) {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xa00 : 0xb00)
            let data1 = Int((keyType << 16) | (down ? 0xa00 : 0xb00))
            if let ev = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            ) {
                ev.cgEvent?.post(tap: .cghidEventTap)
            }
        }
        post(down: true)
        post(down: false)
    }
}
