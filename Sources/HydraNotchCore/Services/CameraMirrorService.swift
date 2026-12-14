import AVFoundation
import Combine
import Foundation

public enum CameraMirrorState: Equatable {
    case idle
    case requesting
    case active
    case denied
    case unavailable(String)
}

@MainActor
public final class CameraMirrorService: ObservableObject {
    @Published public var state: CameraMirrorState = .idle
    @Published public var isMirrored: Bool = true

    nonisolated public let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.hydranotch.camera")
    nonisolated(unsafe) private var isConfigured = false

    public init() {}

    public func startCamera() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            configureAndRun()
        case .notDetermined:
            state = .requesting
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configureAndRun()
                    } else {
                        self?.state = .denied
                    }
                }
            }
        case .denied, .restricted:
            state = .denied
        @unknown default:
            state = .unavailable("Status izin kamera tidak dikenali.")
        }
    }

    public func stopCamera() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
            DispatchQueue.main.async {
                if self.state == .active {
                    self.state = .idle
                }
            }
        }
    }

    private func configureAndRun() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if !self.isConfigured {
                guard let device = AVCaptureDevice.default(for: .video) else {
                    DispatchQueue.main.async {
                        self.state = .unavailable("Kamera FaceTime / webcam tidak ditemukan.")
                    }
                    return
                }
                do {
                    let input = try AVCaptureDeviceInput(device: device)
                    self.session.beginConfiguration()
                    self.session.sessionPreset = .medium
                    if self.session.canAddInput(input) {
                        self.session.addInput(input)
                    }
                    self.session.commitConfiguration()
                    self.isConfigured = true
                } catch {
                    DispatchQueue.main.async {
                        self.state = .unavailable("Gagal membuka kamera: \(error.localizedDescription)")
                    }
                    return
                }
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            DispatchQueue.main.async {
                self.state = .active
            }
        }
    }
}
