import AppKit
import SwiftUI
import UniformTypeIdentifiers

public enum ShotTool: String, CaseIterable, Identifiable {
    case pen = "Pena"
    case arrow = "Panah"
    case text = "Teks"
    case eraser = "Hapus"
    case eyedropper = "Warna"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .pen: return "pencil.tip"
        case .arrow: return "arrow.up.right"
        case .text: return "textformat"
        case .eraser: return "eraser"
        case .eyedropper: return "eyedropper.halffull"
        }
    }
}

public enum ShotInspectorMode: String, CaseIterable, Identifiable {
    case ocr = "OCR"
    case qr = "QR"
    case color = "Warna"

    public var id: String { rawValue }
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

    public func open(
        image: NSImage,
        accent: AccentThemePreset = .monochrome,
        initialMode: HydraShotInitialMode = .annotate
    ) {
        appState?.captureExternalAppSnapshot()
        let contentView = HydraShotEditorView(
            image: image,
            accent: accent,
            initialMode: initialMode,
            onColorPicked: { [weak self] info in
                self?.appState?.colorPickerService.recordPickedColor(info, copyHex: false)
            },
            onClose: { [weak self] in
                self?.window?.close()
                self?.window = nil
            }
        )
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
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
    public let initialMode: HydraShotInitialMode
    public let onColorPicked: (PickedColorInfo) -> Void
    public let onClose: () -> Void

    @State private var selectedTool: ShotTool = .pen
    @State private var strokeSize: ShotStrokeSize = .medium
    @State private var selectedColor: NSColor = NSColor(Color(hex: 0xEF4444))
    @State private var annotations: [ShotAnnotation] = []
    @State private var activeStroke: ShotAnnotation?
    @State private var pendingTextPoint: CGPoint?
    @State private var textInput: String = ""

    @State private var showInspector: Bool = false
    @State private var inspectorMode: ShotInspectorMode = .ocr

    // OCR state
    @State private var ocrText: String = ""
    @State private var isRunningOCR = false
    @State private var ocrError: String?

    // QR state
    @State private var detectedQRCodes: [DetectedQRCode] = []
    @State private var isScanningQR = false
    @State private var qrError: String?
    @State private var hasScannedQR = false

    // Color Picker / Loupe state
    @State private var cachedBitmap: NSBitmapImageRep?
    @State private var loupeScreenPoint: CGPoint?
    @State private var loupeGrid: [[NSColor]] = []
    @State private var hoverColor: PickedColorInfo?
    @State private var pickedColor: PickedColorInfo?
    @State private var pickedPalette: [PickedColorInfo] = []

    @State private var copyFeedback: String?

    private let colorChoices: [(String, NSColor)] = [
        ("Merah", NSColor(Color(hex: 0xEF4444))),
        ("Hijau", NSColor(Color(hex: 0x10B981))),
        ("Kuning", NSColor(Color(hex: 0xF59E0B))),
        ("Biru", NSColor(Color(hex: 0x3B82F6))),
        ("Putih", NSColor.white),
        ("Hitam", NSColor.black)
    ]

    public init(
        image: NSImage,
        accent: AccentThemePreset = .monochrome,
        initialMode: HydraShotInitialMode = .annotate,
        onColorPicked: @escaping (PickedColorInfo) -> Void = { _ in },
        onClose: @escaping () -> Void
    ) {
        self.baseImage = image
        self.accent = accent
        self.initialMode = initialMode
        self.onColorPicked = onColorPicked
        self.onClose = onClose
    }

    public var body: some View {
        let tokens = HydraThemeTokens(isDark: true, isGlassSurface: false, accent: accent)
        VStack(spacing: 0) {
            // Toolbar
            HStack(spacing: 7) {
                ForEach(ShotTool.allCases) { tool in
                    Button {
                        selectTool(tool)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: tool.symbolName)
                            Text(tool.rawValue)
                        }
                        .font(.system(size: 11, weight: selectedTool == tool ? .semibold : .regular))
                        .padding(.horizontal, 8)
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
                .frame(width: 155)

                HStack(spacing: 4) {
                    ForEach(colorChoices, id: \.0) { name, col in
                        Button {
                            selectedColor = col
                        } label: {
                            Circle()
                                .fill(Color(nsColor: col))
                                .frame(width: 15, height: 15)
                                .overlay(
                                    Circle().stroke(selectedColor == col ? tokens.accentFill : tokens.border, lineWidth: selectedColor == col ? 2.2 : 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Warna \(name)")
                    }
                }

                Spacer(minLength: 4)

                Button("Undo") {
                    if !annotations.isEmpty { _ = annotations.removeLast() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(annotations.isEmpty)

                Button {
                    runOCR()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "text.viewfinder")
                        Text("OCR")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    runQRScan(openInspector: true)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "qrcode.viewfinder")
                        Text(detectedQRCodes.isEmpty ? "Scan QR" : "QR (\(detectedQRCodes.count))")
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("Simpan PNG") {
                    savePNG()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    copyAnnotatedImage()
                } label: {
                    Text("Salin")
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
                            // Highlight detected QR code bounding boxes when QR inspector is active
                            if showInspector && inspectorMode == .qr {
                                for qr in detectedQRCodes where qr.boundingBox.width > 0 {
                                    let bx = fitted.minX + qr.boundingBox.minX * fitted.width
                                    let by = fitted.minY + (1.0 - qr.boundingBox.maxY) * fitted.height
                                    let bw = qr.boundingBox.width * fitted.width
                                    let bh = qr.boundingBox.height * fitted.height
                                    let rect = CGRect(x: bx, y: by, width: bw, height: bh)
                                    ctx.stroke(
                                        Path(roundedRect: rect, cornerRadius: 4),
                                        with: .color(HydraColors.jadeBright),
                                        lineWidth: 2.0
                                    )
                                }
                            }
                            for ann in annotations + (activeStroke.map { [$0] } ?? []) {
                                draw(annotation: ann, in: &ctx, canvasRect: fitted)
                            }
                        }
                        .contentShape(Rectangle())
                        .onContinuousHover { phase in
                            guard selectedTool == .eyedropper else {
                                loupeScreenPoint = nil
                                return
                            }
                            switch phase {
                            case .active(let loc):
                                updateLoupe(at: loc, canvasRect: fitted)
                            case .ended:
                                loupeScreenPoint = nil
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    if selectedTool == .eyedropper {
                                        updateLoupe(at: value.location, canvasRect: fitted)
                                    } else {
                                        handleDragChanged(location: value.location, canvasRect: fitted)
                                    }
                                }
                                .onEnded { value in
                                    if selectedTool == .eyedropper {
                                        commitEyedropperPick(at: value.location, canvasRect: fitted)
                                    } else {
                                        handleDragEnded(location: value.location, canvasRect: fitted)
                                    }
                                }
                        )

                        // Custom 9x9 magnifying pixel loupe for Eyedropper tool
                        if selectedTool == .eyedropper, let pt = loupeScreenPoint, let liveCol = hoverColor, !loupeGrid.isEmpty {
                            eyedropperLoupeOverlay(
                                point: pt,
                                color: liveCol,
                                grid: loupeGrid,
                                bounds: geo.size,
                                tokens: tokens
                            )
                        }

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

                if showInspector {
                    Divider().background(tokens.border)
                    inspectorPane(tokens: tokens)
                        .padding(10)
                        .frame(width: 264)
                        .background(tokens.background)
                }
            }
        }
        .background(tokens.background)
        .onAppear {
            handleInitialMode()
        }
        .onExitCommand { onClose() }
    }

    // MARK: - 3-Mode Inspector (OCR | QR | Warna)

    @ViewBuilder
    private func inspectorPane(tokens: HydraThemeTokens) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Picker("", selection: $inspectorMode) {
                    ForEach(ShotInspectorMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)

                Button {
                    showInspector = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(tokens.textSecondary)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help("Tutup panel kanan")
            }

            switch inspectorMode {
            case .ocr:
                ocrInspectorContent(tokens: tokens)
            case .qr:
                qrInspectorContent(tokens: tokens)
            case .color:
                colorInspectorContent(tokens: tokens)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func ocrInspectorContent(tokens: HydraThemeTokens) -> some View {
        HStack {
            Text("Teks Hasil OCR")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(tokens.textPrimary)
            Spacer()
            Button("Salin Teks") {
                copyText(ocrText, feedback: "Teks OCR disalin ke clipboard.")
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
            VStack(alignment: .leading, spacing: 6) {
                Text("Belum ada teks OCR atau tidak ada teks terbaca.")
                    .font(.system(size: 11))
                    .foregroundColor(tokens.textSecondary)
                Button("Jalankan OCR") {
                    runOCR()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        } else {
            TextEditor(text: $ocrText)
                .font(.system(size: 11, design: .monospaced))
                .scrollContentBackground(.hidden)
                .background(tokens.surface)
                .cornerRadius(8)
        }
    }

    @ViewBuilder
    private func qrInspectorContent(tokens: HydraThemeTokens) -> some View {
        HStack {
            Text("QR & Barcode")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(tokens.textPrimary)
            Spacer()
            Button("Pindai Ulang") {
                runQRScan(openInspector: true)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }

        if isScanningQR {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Memindai QR / barcode...")
                    .font(.system(size: 11))
                    .foregroundColor(tokens.textSecondary)
            }
        } else if let err = qrError {
            Text(err)
                .font(.system(size: 11))
                .foregroundColor(tokens.alertText)
        } else if detectedQRCodes.isEmpty {
            Text("Tidak ada QR Code atau barcode terdeteksi pada area tangkapan ini.")
                .font(.system(size: 11))
                .foregroundColor(tokens.textSecondary)
        } else {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(detectedQRCodes) { qr in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(qr.symbology)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(tokens.subtle)
                                    .foregroundColor(tokens.accentText)
                                    .cornerRadius(4)
                                Spacer()
                            }

                            Text(qr.payload)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(tokens.textPrimary)
                                .textSelection(.enabled)
                                .lineLimit(5)

                            HStack(spacing: 6) {
                                Button("Salin Teks") {
                                    copyText(qr.payload, feedback: "Isi QR disalin ke clipboard.")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                if let safeURL = qr.safeWebURL {
                                    Button {
                                        NSWorkspace.shared.open(safeURL)
                                        copyFeedback = "Membuka tautan \(safeURL.host ?? "URL")..."
                                    } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: "safari")
                                            Text("Buka URL")
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(tokens.accentFill)
                                    .controlSize(.small)
                                }
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(tokens.surface)
                        .cornerRadius(8)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func colorInspectorContent(tokens: HydraThemeTokens) -> some View {
        Text("Color Picker (HEX / RGB)")
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(tokens.textPrimary)

        if let active = pickedColor ?? hoverColor {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: active.nsColor))
                        .frame(width: 44, height: 44)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(tokens.border, lineWidth: 1))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(active.hex)
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundColor(tokens.textPrimary)
                        Text(active.rgb)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundColor(tokens.textSecondary)
                    }
                }

                HStack(spacing: 6) {
                    Button("Salin HEX") {
                        copyText(active.hex, feedback: "HEX \(active.hex) disalin ke clipboard.")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(tokens.accentFill)
                    .controlSize(.small)

                    Button("Salin RGB") {
                        copyText(active.rgb, feedback: "RGB \(active.rgb) disalin ke clipboard.")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button("Pakai sebagai Warna Coretan") {
                    selectedColor = active.nsColor
                    selectedTool = .pen
                    copyFeedback = "Warna pena diubah ke \(active.hex)."
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tokens.surface)
            .cornerRadius(8)
        } else {
            Text("Pilih tool Warna (Eyedropper), lalu arahkan & klik piksel mana saja di gambar untuk mengambil kode HEX dan RGB.")
                .font(.system(size: 11))
                .foregroundColor(tokens.textSecondary)
        }

        if !pickedPalette.isEmpty {
            Text("Riwayat Warna Dipilih")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(tokens.textSecondary)
                .padding(.top, 4)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 6)], spacing: 6) {
                ForEach(pickedPalette) { item in
                    Button {
                        pickedColor = item
                        copyText(item.hex, feedback: "HEX \(item.hex) disalin ke clipboard.")
                    } label: {
                        VStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color(nsColor: item.nsColor))
                                .frame(height: 24)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(tokens.border, lineWidth: 1))
                            Text(item.hex)
                                .font(.system(size: 8.5, design: .monospaced))
                                .foregroundColor(tokens.textPrimary)
                        }
                        .padding(4)
                        .background(tokens.surface)
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Custom 9x9 Pixel Magnifying Loupe

    private func eyedropperLoupeOverlay(
        point: CGPoint,
        color: PickedColorInfo,
        grid: [[NSColor]],
        bounds: CGSize,
        tokens: HydraThemeTokens
    ) -> some View {
        let cellSize: CGFloat = 8
        let gridDim = CGFloat(grid.count) * cellSize
        let offsetX: CGFloat = (point.x + gridDim + 28 > bounds.width) ? (point.x - gridDim - 18) : (point.x + 18)
        let offsetY: CGFloat = (point.y + gridDim + 48 > bounds.height) ? max(8, point.y - gridDim - 44) : max(8, point.y - 24)

        return VStack(spacing: 4) {
            ZStack {
                VStack(spacing: 0) {
                    ForEach(0..<grid.count, id: \.self) { rowIdx in
                        HStack(spacing: 0) {
                            ForEach(0..<grid[rowIdx].count, id: \.self) { colIdx in
                                Rectangle()
                                    .fill(Color(nsColor: grid[rowIdx][colIdx]))
                                    .frame(width: cellSize, height: cellSize)
                            }
                        }
                    }
                }
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.9), lineWidth: 2))
                .frame(width: gridDim, height: gridDim)

                Rectangle()
                    .stroke(Color.white, lineWidth: 1.5)
                    .frame(width: cellSize + 1, height: cellSize + 1)
                    .shadow(color: .black, radius: 1)
            }

            HStack(spacing: 5) {
                Circle()
                    .fill(Color(nsColor: color.nsColor))
                    .frame(width: 9, height: 9)
                    .overlay(Circle().stroke(Color.white.opacity(0.7), lineWidth: 0.8))
                Text(color.hex)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color.black.opacity(0.84))
            .cornerRadius(6)
        }
        .offset(x: max(8, offsetX), y: offsetY)
        .allowsHitTesting(false)
    }

    // MARK: - Tool & Sampling Helpers

    private func handleInitialMode() {
        // Lightweight background QR auto-detection (~20ms) so QR badge lights up automatically
        runQRScan(openInspector: initialMode == .qr)
        switch initialMode {
        case .annotate:
            break
        case .ocr:
            runOCR()
        case .qr:
            inspectorMode = .qr
            showInspector = true
        case .color:
            selectTool(.eyedropper)
        }
    }

    private func selectTool(_ tool: ShotTool) {
        selectedTool = tool
        if tool == .eyedropper {
            if cachedBitmap == nil {
                cachedBitmap = HydraColorFormatter.makeSRGBBitmap(from: baseImage)
            }
            inspectorMode = .color
            showInspector = true
        } else {
            loupeScreenPoint = nil
        }
    }

    private func updateLoupe(at location: CGPoint, canvasRect: CGRect) {
        guard canvasRect.contains(location), canvasRect.width > 1, canvasRect.height > 1 else {
            loupeScreenPoint = nil
            return
        }
        if cachedBitmap == nil {
            cachedBitmap = HydraColorFormatter.makeSRGBBitmap(from: baseImage)
        }
        guard let bmp = cachedBitmap else { return }
        let nx = min(max(0, (location.x - canvasRect.minX) / canvasRect.width), 1)
        let ny = min(max(0, (location.y - canvasRect.minY) / canvasRect.height), 1)
        let norm = CGPoint(x: nx, y: ny)
        loupeScreenPoint = location
        hoverColor = HydraColorFormatter.samplePixel(at: norm, in: bmp)
        loupeGrid = HydraColorFormatter.sampleGrid(around: norm, in: bmp, radius: 4)
    }

    private func commitEyedropperPick(at location: CGPoint, canvasRect: CGRect) {
        updateLoupe(at: location, canvasRect: canvasRect)
        guard let picked = hoverColor else { return }
        pickedColor = picked
        pickedPalette.removeAll { $0.hex == picked.hex }
        pickedPalette.insert(picked, at: 0)
        if pickedPalette.count > 8 {
            pickedPalette = Array(pickedPalette.prefix(8))
        }
        inspectorMode = .color
        showInspector = true
        onColorPicked(picked)
        copyText(picked.hex, feedback: "Warna \(picked.hex) (\(picked.rgb)) disalin ke clipboard.")
    }

    private func copyText(_ text: String, feedback: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        copyFeedback = feedback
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
        case .eraser, .eyedropper:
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
        inspectorMode = .ocr
        showInspector = true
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

    private func runQRScan(openInspector: Bool) {
        if openInspector {
            inspectorMode = .qr
            showInspector = true
        }
        isScanningQR = true
        qrError = nil
        HydraShotService.detectBarcodes(in: baseImage) { result in
            isScanningQR = false
            hasScannedQR = true
            switch result {
            case .success(let codes):
                detectedQRCodes = codes
                if openInspector && codes.count == 1 {
                    copyText(codes[0].payload, feedback: "QR terdeteksi & otomatis disalin ke clipboard.")
                }
            case .failure(let err):
                qrError = err.localizedDescription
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
