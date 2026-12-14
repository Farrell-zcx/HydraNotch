import AVFoundation
import AppKit
import Combine
import Foundation
import Speech

public enum DictationFormatter {
    private static let fillerPattern = try! NSRegularExpression(
        pattern: #"(?i)\b(e+h+|h+m+|u+m+|e+m+|anu)\b[,.]*"#
    )

    public static func format(
        raw: String,
        style: DictationStyle,
        removeFillers: Bool,
        vocabulary: [CustomVocabEntry]
    ) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        if removeFillers {
            let range = NSRange(location: 0, length: (text as NSString).length)
            text = fillerPattern.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
        }

        for entry in vocabulary {
            let spoken = entry.spoken.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !spoken.isEmpty else { continue }
            let escaped = NSRegularExpression.escapedPattern(for: spoken)
            if let regex = try? NSRegularExpression(pattern: "(?i)\\b\(escaped)\\b") {
                let r = NSRange(location: 0, length: (text as NSString).length)
                text = regex.stringByReplacingMatches(in: text, range: r, withTemplate: entry.replacement)
            }
        }

        while text.contains("  ") {
            text = text.replacingOccurrences(of: "  ", with: " ")
        }
        text = text.replacingOccurrences(of: " ,", with: ",")
            .replacingOccurrences(of: " .", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !text.isEmpty else { return "" }

        if style == .formal {
            let first = text.prefix(1).uppercased()
            text = first + text.dropFirst()
            if let last = text.last, !".!?".contains(last) {
                text.append(".")
            }
        }
        return text
    }
}

public enum HydraTypeStatus: Equatable {
    case idle
    case requestingPermission
    case listening
    case permissionDenied(String)
    case error(String)
}

@MainActor
public final class HydraTypeService: ObservableObject {
    @Published public var status: HydraTypeStatus = .idle
    @Published public var liveTranscript: String = ""
    @Published public var lastFormattedResult: String = ""
    @Published public var statusNote: String = ""
    @Published public var onDeviceAvailable: Bool = false

    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var currentSettings: AppSettings = AppSettings()

    public init() {}

    public func configure(settings: AppSettings) {
        currentSettings = settings
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: settings.dictationLanguage.rawValue))
        onDeviceAvailable = recognizer?.supportsOnDeviceRecognition ?? false
    }

    public func toggleDictation(settings: AppSettings) {
        currentSettings = settings
        if status == .listening {
            stopAndCommit()
        } else {
            startDictation(settings: settings)
        }
    }

    public func startDictation(settings: AppSettings) {
        currentSettings = settings
        guard settings.dictationEnabled else {
            statusNote = "Aktifkan toggle HydraType terlebih dahulu untuk mulai dikte."
            return
        }
        status = .requestingPermission
        statusNote = "Memeriksa izin Mikrofon dan Speech Recognition..."

        SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch authStatus {
                case .authorized:
                    AVCaptureDevice.requestAccess(for: .audio) { micGranted in
                        DispatchQueue.main.async {
                            if micGranted {
                                self.beginAudioSession()
                            } else {
                                self.status = .permissionDenied("Izin Mikrofon ditolak. Buka System Settings > Privacy & Security > Microphone.")
                            }
                        }
                    }
                case .denied, .restricted:
                    self.status = .permissionDenied("Izin Speech Recognition ditolak di System Settings > Privacy & Security.")
                case .notDetermined:
                    self.status = .error("Izin Speech Recognition belum dikonfirmasi.")
                @unknown default:
                    self.status = .error("Status izin Speech tidak dikenali.")
                }
            }
        }
    }

    public func stopAndCommit() {
        let raw = liveTranscript
        stopEngineOnly()
        status = .idle

        let formatted = DictationFormatter.format(
            raw: raw,
            style: currentSettings.dictationStyle,
            removeFillers: currentSettings.removeFillers,
            vocabulary: currentSettings.customVocabulary
        )
        guard !formatted.isEmpty else {
            statusNote = "Tidak ada suara yang terdeteksi."
            return
        }
        lastFormattedResult = formatted
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(formatted, forType: .string)

        if currentSettings.autoPasteAfterDictation {
            if AXIsProcessTrusted() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    Self.simulatePaste()
                }
                statusNote = "Teks ditempel dan disalin ke clipboard."
            } else {
                statusNote = "Disalin ke clipboard (aktifkan izin Accessibility untuk tempel otomatis)."
            }
        } else {
            statusNote = "Hasil dikte disalin ke clipboard."
        }
    }

    public func cancel() {
        stopEngineOnly()
        liveTranscript = ""
        status = .idle
        statusNote = "Dikte dibatalkan."
    }

    private func beginAudioSession() {
        stopEngineOnly()
        let locale = Locale(identifier: currentSettings.dictationLanguage.rawValue)
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            status = .error("Recognizer bahasa \(currentSettings.dictationLanguage.label) sedang tidak tersedia.")
            return
        }
        onDeviceAvailable = recognizer.supportsOnDeviceRecognition

        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        liveTranscript = ""
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            status = .error("Gagal memulai mikrofon: \(error.localizedDescription)")
            return
        }

        self.audioEngine = engine
        self.recognitionRequest = request
        self.status = .listening
        self.statusNote = recognizer.supportsOnDeviceRecognition
            ? "Mendengarkan (offline on-device)..."
            : "Mendengarkan (menggunakan layanan Apple Speech)..."

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let result = result {
                    self.liveTranscript = result.bestTranscription.formattedString
                }
                if let error = error, self.status == .listening {
                    self.status = .error("Dikte berhenti: \(error.localizedDescription)")
                    self.stopEngineOnly()
                }
            }
        }
    }

    private func stopEngineOnly() {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        audioEngine = nil
        recognitionRequest = nil
        recognitionTask = nil
    }

    private static func simulatePaste() {
        let src = CGEventSource(stateID: .hidSystemState)
        let vKeyCode: CGKeyCode = 9
        let keyDown = CGEvent(keyboardEventSource: src, virtualKey: vKeyCode, keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: src, virtualKey: vKeyCode, keyDown: false)
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
}
