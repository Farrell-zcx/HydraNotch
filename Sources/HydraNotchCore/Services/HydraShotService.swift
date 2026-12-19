import AppKit
import Combine
import Foundation
import Vision

public enum HydraShotInitialMode: Equatable, Sendable {
    case annotate
    case ocr
    case qr
    case color
}

public enum HydraQRValidator {
    public static func safeWebURL(from payload: String) -> URL? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let comps = URLComponents(string: trimmed),
              let scheme = comps.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = comps.host,
              !host.isEmpty else {
            return nil
        }
        return comps.url
    }
}

@MainActor
public final class HydraShotService: ObservableObject {
    @Published public var isCapturing: Bool = false
    @Published public var lastError: String?

    public var onImageCaptured: ((NSImage, HydraShotInitialMode) -> Void)?

    public init() {}

    public func captureInteractiveRegion(initialMode: HydraShotInitialMode = .annotate) {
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
                        self.onImageCaptured?(img, initialMode)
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

    public func captureQuickQR() {
        captureInteractiveRegion(initialMode: .qr)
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

    nonisolated public static func detectBarcodes(in image: NSImage, completion: @escaping (Result<[DetectedQRCode], Error>) -> Void) {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            completion(.failure(NSError(domain: "HydraShot", code: 2, userInfo: [NSLocalizedDescriptionKey: "Gambar tidak dapat diproses untuk pemindaian QR."])))
            return
        }
        detectBarcodes(in: cgImage, completion: completion)
    }

    nonisolated public static func detectBarcodes(in cgImage: CGImage, completion: @escaping (Result<[DetectedQRCode], Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let codes = try detectBarcodesSync(in: cgImage)
                DispatchQueue.main.async { completion(.success(codes)) }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }

    nonisolated public static func detectBarcodesSync(in cgImage: CGImage) throws -> [DetectedQRCode] {
        var found: [DetectedQRCode] = []
        var requestError: Error?
        let request = VNDetectBarcodesRequest { req, err in
            if let err = err {
                requestError = err
                return
            }
            let observations = req.results as? [VNBarcodeObservation] ?? []
            var seen = Set<String>()
            for obs in observations {
                guard let raw = obs.payloadStringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !raw.isEmpty else {
                    continue
                }
                let key = "\(obs.symbology.rawValue)|\(raw)"
                if seen.contains(key) { continue }
                seen.insert(key)
                found.append(
                    DetectedQRCode(
                        payload: raw,
                        symbology: friendlySymbology(obs.symbology),
                        boundingBox: obs.boundingBox,
                        safeWebURL: HydraQRValidator.safeWebURL(from: raw)
                    )
                )
            }
        }
        request.symbologies = [.qr, .microQR, .aztec, .dataMatrix, .ean13, .code128]
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try handler.perform([request])
        if let err = requestError {
            throw err
        }
        return found
    }

    nonisolated private static func friendlySymbology(_ sym: VNBarcodeSymbology) -> String {
        switch sym {
        case .qr: return "QR Code"
        case .microQR: return "Micro QR"
        case .aztec: return "Aztec"
        case .dataMatrix: return "Data Matrix"
        case .ean13: return "EAN-13"
        case .code128: return "Code 128"
        default: return sym.rawValue
        }
    }
}
