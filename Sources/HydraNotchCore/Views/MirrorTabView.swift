import AVFoundation
import AppKit
import SwiftUI

public struct MirrorTabView: View {
    @ObservedObject public var mirror: CameraMirrorService
    public let shapeStyle: MirrorShapeStyle
    public let tokens: HydraThemeTokens

    public init(mirror: CameraMirrorService, shapeStyle: MirrorShapeStyle = .rounded, tokens: HydraThemeTokens) {
        self.mirror = mirror
        self.shapeStyle = shapeStyle
        self.tokens = tokens
    }

    public var body: some View {
        let isCircle = shapeStyle == .circle
        let frameW: CGFloat = isCircle ? 128 : 240
        let frameH: CGFloat = 128

        HStack(spacing: 16) {
            ZStack {
                if isCircle {
                    Circle().fill(tokens.surface)
                } else {
                    RoundedRectangle(cornerRadius: 12).fill(tokens.surface)
                }

                switch mirror.state {
                case .active:
                    if isCircle {
                        CameraPreviewRepresentable(session: mirror.session, isMirrored: mirror.isMirrored)
                            .clipShape(Circle())
                    } else {
                        CameraPreviewRepresentable(session: mirror.session, isMirrored: mirror.isMirrored)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                case .idle:
                    VStack(spacing: 6) {
                        Image(systemName: "camera.viewfinder")
                            .font(.system(size: 20))
                            .foregroundColor(tokens.textSecondary)
                        Button {
                            mirror.startCamera()
                        } label: {
                            Text("Nyalakan")
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(tokens.accentFill)
                                .foregroundColor(tokens.accentForeground)
                                .cornerRadius(7)
                        }
                        .buttonStyle(.plain)
                    }
                case .requesting:
                    VStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Meminta izin...")
                            .font(.system(size: 10))
                            .foregroundColor(tokens.textSecondary)
                    }
                case .denied:
                    VStack(spacing: 5) {
                        Image(systemName: "video.slash")
                            .font(.system(size: 16))
                            .foregroundColor(tokens.alertText)
                        Text("Izin Ditolak")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(tokens.textPrimary)
                        Button("Buka Privasi") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                case .unavailable(let reason):
                    Text(reason)
                        .font(.system(size: 10))
                        .foregroundColor(tokens.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(10)
                }
            }
            .frame(width: frameW, height: frameH)
            .overlay(
                Group {
                    if isCircle {
                        Circle().stroke(tokens.border, lineWidth: 1)
                    } else {
                        RoundedRectangle(cornerRadius: 12).stroke(tokens.border, lineWidth: 1)
                    }
                }
            )

            VStack(alignment: .leading, spacing: 8) {
                Text("Cermin Meeting")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(tokens.textPrimary)
                Text("Cek kamera dan pencahayaan cepat sebelum rapat. Bentuk bingkai dapat diganti di Settings > Appearance.")
                    .font(.system(size: 10.5))
                    .foregroundColor(tokens.textSecondary)
                    .lineLimit(2)

                Toggle("Mirror horizontal", isOn: $mirror.isMirrored)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11))
                    .foregroundColor(tokens.textPrimary)

                if mirror.state == .active {
                    Button("Matikan Kamera") { mirror.stopCamera() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                } else {
                    Button {
                        mirror.startCamera()
                    } label: {
                        Text("Nyalakan Cermin")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(tokens.accentFill)
                            .foregroundColor(tokens.accentForeground)
                            .cornerRadius(7)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct CameraPreviewRepresentable: NSViewRepresentable {
    let session: AVCaptureSession
    let isMirrored: Bool

    func makeNSView(context: Context) -> CameraLayerHostView {
        let view = CameraLayerHostView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateNSView(_ nsView: CameraLayerHostView, context: Context) {
        if let conn = nsView.previewLayer.connection, conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = isMirrored
        }
    }
}

private final class CameraLayerHostView: NSView {
    let previewLayer = AVCaptureVideoPreviewLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer = previewLayer
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        previewLayer.frame = bounds
    }
}
