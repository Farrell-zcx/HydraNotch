import AppKit
import Combine
import Foundation
import Vision

@MainActor
public final class HydraShotService: ObservableObject {
    @Published public var isCapturing: Bool = false
    @Published public var lastError: String?

    public var onImageCaptured: ((NSImage) -> Void)?

    public init() {}

    public func captureInteractiveRegion() {
        guard !isCapturing else { return }
        isCapturing = true
        lastError = nil
        let tmpPath = NSTemporaryDirectory() + "hydrashot-\(UUID().uuidString).png"

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            proc.arguments = ["-i", "-s", tmpPath]
            let errPipe = Pipe()
            proc.standardError = errPipe
            do {
                try proc.run()
                proc.waitUntilExit()
                let img = FileManager.default.fileExists(atPath: tmpPath) ? NSImage(contentsOfFile: tmpPath) : nil
                try? FileManager.default.removeItem(atPath: tmpPath)
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    self.isCapturing = false
                    if let img = img {
                        self.onImageCaptured?(img)
                    } else if proc.terminationStatus != 0 {
                        self.lastError = "Screenshot dibatalkan atau izin Screen Recording belum diberikan."
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.isCapturing = false
                    self?.lastError = "Gagal menjalankan screencapture: \(error.localizedDescription)"
                }
            }
        }
    }

    public static func recognizeText(in image: NSImage, completion: @escaping (Result<String, Error>) -> Void) {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            completion(.failure(NSError(domain: "HydraShot", code: 1, userInfo: [NSLocalizedDescriptionKey: "Gambar tidak dapat diproses untuk OCR."])))
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            let request = VNRecognizeTextRequest { req, err in
                if let err = err {
                    DispatchQueue.main.async { completion(.failure(err)) }
                    return
                }
                let observations = req.results as? [VNRecognizedTextObservation] ?? []
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                let joined = lines.joined(separator: "\n")
                DispatchQueue.main.async { completion(.success(joined)) }
            }
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["id-ID", "en-US"]
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }
}
