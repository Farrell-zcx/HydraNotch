import AppKit
import SwiftUI
import UniformTypeIdentifiers

public enum ShotTool: String, CaseIterable, Identifiable {
    case pen = "Pena"
    case arrow = "Panah"
    case text = "Teks"
    case eraser = "Hapus"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .pen: return "pencil.tip"
        case .arrow: return "arrow.up.right"
        case .text: return "textformat"
        case .eraser: return "eraser"
        }
    }
}

public enum ShotStrokeSize: CGFloat, CaseIterable, Identifiable {
    case thin = 2.5
    case medium = 5.5
    case thick = 10.0

    public var id: CGFloat { rawValue }

    public var label: String {
        switch self {
        case .thin: return "Tipis"
        case .medium: return "Sedang"
        case .thick: return "Tebal"
        }
    }
}

public struct ShotAnnotation: Identifiable {
    public let id = UUID()
    public var tool: ShotTool
    public var color: NSColor
    public var lineWidth: CGFloat
    public var points: [CGPoint]
    public var text: String?
}

@MainActor
public final class HydraShotWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private weak var appState: AppState?

    public init(appState: AppState? = nil) {
        self.appState = appState
        super.init()
    }

    public func open(image: NSImage, accent: AccentThemePreset = .monochrome) {
        appState?.captureExternalAppSnapshot()
        let contentView = HydraShotEditorView(image: image, accent: accent, onClose: { [weak self] in
            self?.window?.close()
            self?.window = nil
        })
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 620),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "HydraShot Editor"
        win.center()
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentView = NSHostingView(rootView: contentView)
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = win
    }

    public func windowWillClose(_ notification: Notification) {
        appState?.restoreExternalFocus()
    }
}

public struct HydraShotEditorView: View {
    public let baseImage: NSImage
    public let accent: AccentThemePreset
    public let onClose: () -> Void

    @State private var selectedTool: ShotTool = .pen
    @State private var strokeSize: ShotStrokeSize = .medium
    @State private var selectedColor: NSColor = NSColor(Color(hex: 0xEF4444))
    @State private var annotations: [ShotAnnotation] = []
    @State private var activeStroke: ShotAnnotation?
    @State private var pendingTextPoint: CGPoint?
    @State private var textInput: String = ""
    @State private var ocrText: String = ""
    @State private var isRunningOCR = false
    @State private var ocrError: String?
    @State private var showOCRPanel = false
    @State private var copyFeedback: String?

    private let colorChoices: [(String, NSColor)] = [
        ("Merah", NSColor(Color(hex: 0xEF4444))),
        ("Hijau", NSColor(Color(hex: 0x10B981))),
        ("Kuning", NSColor(Color(hex: 0xF59E0B))),
        ("Biru", NSColor(Color(hex: 0x3B82F6))),
        ("Putih", NSColor.white),
        ("Hitam", NSColor.black)
    ]

    public init(image: NSImage, accent: AccentThemePreset = .monochrome, onClose: @escaping () -> Void) {
        self.baseImage = image
        self.accent = accent
        self.onClose = onClose
    }

    public var body: some View {
        let tokens = HydraThemeTokens(isDark: true, isGlassSurface: false, accent: accent)
        VStack(spacing: 0) {
            // Toolbar
            HStack(spacing: 8) {
                ForEach(ShotTool.allCases) { tool in
                    Button {
                        selectedTool = tool
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: tool.symbolName)
                            Text(tool.rawValue)
                        }
                        .font(.system(size: 11, weight: selectedTool == tool ? .semibold : .regular))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(selectedTool == tool ? tokens.accentFill : tokens.subtle)
                        .foregroundColor(selectedTool == tool ? tokens.accentForeground : tokens.textPrimary)
                        .cornerRadius(7)
                    }
                    .buttonStyle(.plain)
                }

                Divider().frame(height: 18)

                Picker("Ukuran", selection: $strokeSize) {
                    ForEach(ShotStrokeSize.allCases) { s in
                        Text(s.label).tag(s)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 170)

                HStack(spacing: 5) {
                    ForEach(colorChoices, id: \.0) { name, col in
                        Button {
                            selectedColor = col
                        } label: {
                            Circle()
                                .fill(Color(nsColor: col))
                                .frame(width: 16, height: 16)
                                .overlay(
                                    Circle().stroke(selectedColor == col ? tokens.accentFill : tokens.border, lineWidth: selectedColor == col ? 2.2 : 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Warna \(name)")
                    }
                }

                Spacer()

                Button("Undo") {
                    if !annotations.isEmpty { _ = annotations.removeLast() }
                }
                .buttonStyle(.bordered)
                .disabled(annotations.isEmpty)

                Button {
                    runOCR()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "text.viewfinder")
                        Text("Ambil Teks")
                    }
                }
                .buttonStyle(.bordered)

                Button("Simpan PNG") {
                    savePNG()
                }
                .buttonStyle(.bordered)

                Button {
                    copyAnnotatedImage()
                } label: {
                    Text("Salin Gambar")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(tokens.accentFill)
                        .foregroundColor(tokens.accentForeground)
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("c", modifiers: .command)
            }
            .padding(10)
            .background(tokens.surface)

            if let fb = copyFeedback {
                HStack {
                    Text(fb)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(tokens.accentText)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(tokens.background)
            }

            HStack(spacing: 0) {
                // Interactive canvas
                GeometryReader { geo in
                    let fitted = fitRect(imageSize: baseImage.size, in: geo.size.insetBy(16))
                    ZStack(alignment: .topLeading) {
                        Color(hex: 0x0A0C10)
                        Image(nsImage: baseImage)
                            .resizable()
                            .frame(width: fitted.width, height: fitted.height)
                            .position(x: fitted.midX, y: fitted.midY)

                        Canvas { ctx, _ in
                            for ann in annotations + (activeStroke.map { [$0] } ?? []) {
                                draw(annotation: ann, in: &ctx, canvasRect: fitted)
                            }
                        }
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    handleDragChanged(location: value.location, canvasRect: fitted)
                                }
                                .onEnded { value in
                                    handleDragEnded(location: value.location, canvasRect: fitted)
                                }
                        )

                        if let pt = pendingTextPoint {
                            HStack(spacing: 6) {
                                TextField("Tulis teks...", text: $textInput)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 170)
                                    .onSubmit(commitText)
                                Button("OK") { commitText() }
                                    .buttonStyle(.borderedProminent)
                                    .tint(tokens.accentFill)
                                Button("Batal") { pendingTextPoint = nil }
                                    .buttonStyle(.bordered)
                            }
                            .padding(6)
                            .background(tokens.surface)
                            .cornerRadius(8)
                            .offset(
                                x: min(max(8, fitted.minX + pt.x * fitted.width), max(8, geo.size.width - 280)),
                                y: min(max(8, fitted.minY + pt.y * fitted.height), max(8, geo.size.height - 44))
                            )
                        }
                    }
                }

                if showOCRPanel {
                    Divider().background(tokens.border)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Teks Hasil OCR")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(tokens.textPrimary)
                            Spacer()
                            Button("Salin Teks") {
                                let pb = NSPasteboard.general
                                pb.clearContents()
                                pb.setString(ocrText, forType: .string)
                                copyFeedback = "Teks OCR disalin ke clipboard."
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(tokens.accentFill)
                            .controlSize(.small)
                            .disabled(ocrText.isEmpty)
                        }

                        if isRunningOCR {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small)
                                Text("Membaca teks dari gambar...")
                                    .font(.system(size: 11))
                                    .foregroundColor(tokens.textSecondary)
                            }
                        } else if let err = ocrError {
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundColor(tokens.alertText)
                        } else if ocrText.isEmpty {
                            Text("Tidak ada teks yang terbaca pada gambar ini.")
                                .font(.system(size: 11))
                                .foregroundColor(tokens.textSecondary)
                        } else {
                            TextEditor(text: $ocrText)
                                .font(.system(size: 11, design: .monospaced))
                                .scrollContentBackground(.hidden)
                                .background(tokens.surface)
                                .cornerRadius(8)
                        }
                        Spacer()
                    }
                    .padding(10)
                    .frame(width: 260)
                    .background(tokens.background)
                }
            }
        }
        .background(tokens.background)
        .onExitCommand { onClose() }
    }

    private func handleDragChanged(location: CGPoint, canvasRect: CGRect) {
        guard canvasRect.width > 1, canvasRect.height > 1 else { return }
        let nx = min(max(0, (location.x - canvasRect.minX) / canvasRect.width), 1)
        let ny = min(max(0, (location.y - canvasRect.minY) / canvasRect.height), 1)
        let normPt = CGPoint(x: nx, y: ny)

        if selectedTool == .eraser {
            annotations.removeAll { ann in
                ann.points.contains { p in
                    hypot(p.x - normPt.x, p.y - normPt.y) < 0.035
                }
            }
            return
        }

        if selectedTool == .text {
            return
        }

        if activeStroke == nil {
            activeStroke = ShotAnnotation(
                tool: selectedTool,
                color: selectedColor,
                lineWidth: strokeSize.rawValue,
                points: [normPt]
            )
        } else if selectedTool == .pen {
            activeStroke?.points.append(normPt)
        } else if selectedTool == .arrow {
            if let start = activeStroke?.points.first {
                activeStroke?.points = [start, normPt]
            }
        }
    }

    private func handleDragEnded(location: CGPoint, canvasRect: CGRect) {
        guard canvasRect.width > 1, canvasRect.height > 1 else { return }
        if selectedTool == .text {
            let nx = min(max(0, (location.x - canvasRect.minX) / canvasRect.width), 1)
            let ny = min(max(0, (location.y - canvasRect.minY) / canvasRect.height), 1)
            pendingTextPoint = CGPoint(x: nx, y: ny)
            textInput = ""
            return
        }
        if let stroke = activeStroke {
            annotations.append(stroke)
            activeStroke = nil
        }
    }

    private func commitText() {
        guard let pt = pendingTextPoint else { return }
        let trimmed = textInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            annotations.append(
                ShotAnnotation(
                    tool: .text,
                    color: selectedColor,
                    lineWidth: strokeSize.rawValue,
                    points: [pt],
                    text: trimmed
                )
            )
        }
        pendingTextPoint = nil
        textInput = ""
    }

    private func draw(annotation: ShotAnnotation, in ctx: inout GraphicsContext, canvasRect: CGRect) {
        let pts = annotation.points.map {
            CGPoint(x: canvasRect.minX + $0.x * canvasRect.width, y: canvasRect.minY + $0.y * canvasRect.height)
        }
        let color = Color(nsColor: annotation.color)
        switch annotation.tool {
        case .pen:
            guard pts.count >= 2 else { return }
            var p = Path()
            p.move(to: pts[0])
            for pt in pts.dropFirst() { p.addLine(to: pt) }
            ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: annotation.lineWidth, lineCap: .round, lineJoin: .round))
        case .arrow:
            guard let start = pts.first, let end = pts.last, start != end else { return }
            var p = Path()
            p.move(to: start)
            p.addLine(to: end)
            let angle = atan2(end.y - start.y, end.x - start.x)
            let headLen: CGFloat = max(12, annotation.lineWidth * 2.6)
            p.move(to: end)
            p.addLine(to: CGPoint(x: end.x - headLen * cos(angle - .pi / 6), y: end.y - headLen * sin(angle - .pi / 6)))
            p.move(to: end)
            p.addLine(to: CGPoint(x: end.x - headLen * cos(angle + .pi / 6), y: end.y - headLen * sin(angle + .pi / 6)))
            ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: annotation.lineWidth, lineCap: .round, lineJoin: .round))
        case .text:
            guard let pos = pts.first, let str = annotation.text else { return }
            let fontSize = max(14, annotation.lineWidth * 3.0)
            let resolved = Text(str).font(.system(size: fontSize, weight: .semibold)).foregroundColor(color)
            ctx.draw(resolved, at: pos, anchor: .topLeading)
        case .eraser:
            break
        }
    }

    private func renderAnnotatedImage() -> NSImage {
        let size = baseImage.size
        let out = NSImage(size: size)
        out.lockFocus()
        baseImage.draw(in: NSRect(origin: .zero, size: size))
        if let cgCtx = NSGraphicsContext.current?.cgContext {
            for ann in annotations {
                let pts = ann.points.map {
                    CGPoint(x: $0.x * size.width, y: (1.0 - $0.y) * size.height)
                }
                cgCtx.setStrokeColor(ann.color.cgColor)
                cgCtx.setFillColor(ann.color.cgColor)
                cgCtx.setLineWidth(ann.lineWidth * max(1.0, size.width / 700.0))
                cgCtx.setLineCap(.round)
                cgCtx.setLineJoin(.round)

                if ann.tool == .pen, pts.count >= 2 {
                    cgCtx.beginPath()
                    cgCtx.move(to: pts[0])
                    for p in pts.dropFirst() { cgCtx.addLine(to: p) }
                    cgCtx.strokePath()
                } else if ann.tool == .arrow, let s = pts.first, let e = pts.last, s != e {
                    cgCtx.beginPath()
                    cgCtx.move(to: s)
                    cgCtx.addLine(to: e)
                    let angle = atan2(e.y - s.y, e.x - s.x)
                    let head = max(14.0, ann.lineWidth * 3.0) * max(1.0, size.width / 700.0)
                    cgCtx.move(to: e)
                    cgCtx.addLine(to: CGPoint(x: e.x - head * cos(angle - .pi / 6), y: e.y - head * sin(angle - .pi / 6)))
                    cgCtx.move(to: e)
                    cgCtx.addLine(to: CGPoint(x: e.x - head * cos(angle + .pi / 6), y: e.y - head * sin(angle + .pi / 6)))
                    cgCtx.strokePath()
                } else if ann.tool == .text, let pos = pts.first, let str = ann.text {
                    let fontSize = max(14, ann.lineWidth * 3.0) * max(1.0, size.width / 700.0)
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: NSFont.systemFont(ofSize: fontSize, weight: .semibold),
                        .foregroundColor: ann.color
                    ]
                    (str as NSString).draw(at: CGPoint(x: pos.x, y: pos.y - fontSize), withAttributes: attrs)
                }
            }
        }
        out.unlockFocus()
        return out
    }

    private func copyAnnotatedImage() {
        let rendered = renderAnnotatedImage()
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([rendered])
        copyFeedback = "Gambar hasil coretan disalin ke clipboard (Cmd+C)."
    }

    private func savePNG() {
        let rendered = renderAnnotatedImage()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "HydraShot-\(Int(Date().timeIntervalSince1970)).png"
        if panel.runModal() == .OK, let url = panel.url,
           let tiff = rendered.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: url, options: .atomic)
            copyFeedback = "Disimpan ke \(url.lastPathComponent)."
        }
    }

    private func runOCR() {
        showOCRPanel = true
        isRunningOCR = true
        ocrError = nil
        HydraShotService.recognizeText(in: baseImage) { result in
            isRunningOCR = false
            switch result {
            case .success(let text):
                ocrText = text
            case .failure(let err):
                ocrError = err.localizedDescription
            }
        }
    }

    private func fitRect(imageSize: CGSize, in bounds: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            return .zero
        }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(x: 16 + (bounds.width - w) / 2, y: 16 + (bounds.height - h) / 2, width: w, height: h)
    }
}

private extension CGSize {
    func insetBy(_ d: CGFloat) -> CGSize {
        CGSize(width: max(1, width - d * 2), height: max(1, height - d * 2))
    }
}
