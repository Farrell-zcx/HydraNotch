import AppKit
import SwiftUI

public struct BoardShelfTabView: View {
    @ObservedObject public var board: ClipboardShelfService
    public let settings: AppSettings
    public let tokens: HydraThemeTokens

    @State private var searchQuery: String = ""
    @State private var copiedID: UUID?

    public init(board: ClipboardShelfService, settings: AppSettings, tokens: HydraThemeTokens) {
        self.board = board
        self.settings = settings
        self.tokens = tokens
    }

    private var filteredClipboard: [ClipboardEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return board.clipboardItems }
        return board.clipboardItems.filter {
            $0.textPreview.lowercased().contains(q) || ($0.fullText?.lowercased().contains(q) ?? false)
        }
    }

    public var body: some View {
        HStack(spacing: 12) {
            // Left: Clipboard History (Board)
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    TextField("Cari riwayat copy...", text: $searchQuery)
                        .textFieldStyle(.roundedBorder)
                    Button("Bersihkan") {
                        board.clearUnpinnedClipboard()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(board.clipboardItems.allSatisfy { $0.isPinned })
                }

                if filteredClipboard.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "doc.on.clipboard")
                            .font(.system(size: 20))
                            .foregroundColor(tokens.textSecondary)
                        Text(board.clipboardItems.isEmpty ? "Riwayat clipboard masih kosong" : "Tidak ada hasil untuk \"\(searchQuery)\"")
                            .font(.system(size: 11))
                            .foregroundColor(tokens.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(filteredClipboard) { entry in
                                HStack(spacing: 8) {
                                    if entry.kind == .image, let img = board.imageForEntry(entry) {
                                        Image(nsImage: img)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(width: 32, height: 32)
                                            .cornerRadius(6)
                                    } else {
                                        Image(systemName: "doc.text")
                                            .font(.system(size: 12))
                                            .foregroundColor(tokens.accentText)
                                    }

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.textPreview)
                                            .font(.system(size: 11))
                                            .foregroundColor(tokens.textPrimary)
                                            .lineLimit(2)
                                        if copiedID == entry.id {
                                            Text("Tersalin")
                                                .font(.system(size: 9, weight: .semibold))
                                                .foregroundColor(tokens.accentText)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        board.copyToPasteboard(entry)
                                        copiedID = entry.id
                                    }

                                    Button {
                                        board.togglePin(entry.id)
                                    } label: {
                                        Image(systemName: entry.isPinned ? "pin.fill" : "pin")
                                            .font(.system(size: 10))
                                            .foregroundColor(entry.isPinned ? tokens.accentText : tokens.textSecondary)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(entry.isPinned ? "Lepas pin" : "Pin item")

                                    Button {
                                        board.deleteClipboardItem(entry.id)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 10))
                                            .foregroundColor(tokens.textSecondary)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Hapus item")
                                }
                                .padding(7)
                                .background(tokens.surface)
                                .cornerRadius(8)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)

            Divider().background(tokens.border)

            // Right: File Drop Shelf wrapped in native AppKit NSDraggingDestination
            VStack(spacing: 8) {
                HStack {
                    Text("Shelf File")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(tokens.textPrimary)
                    Spacer()
                    Button("Tambah File") {
                        pickFile()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                ShelfDropContainer(
                    isDropTargeted: board.isDropTargetActive,
                    isInternalDragActive: { board.isDraggingOut },
                    onTargetedChanged: { active in
                        if board.isDropTargetActive != active {
                            board.isDropTargetActive = active
                        }
                    },
                    onDropFiles: { urls in
                        board.addShelfURLs(urls)
                    }
                ) {
                    ZStack {
                        if board.shelfFiles.isEmpty {
                            VStack(spacing: 6) {
                                Image(systemName: "tray.and.arrow.down")
                                    .font(.system(size: 20))
                                    .foregroundColor(board.isDropTargetActive ? tokens.accentText : tokens.textSecondary)
                                Text(board.isDropTargetActive ? "Lepaskan untuk simpan ke Shelf" : "Seret file dari Finder ke sini")
                                    .font(.system(size: 11))
                                    .foregroundColor(board.isDropTargetActive ? tokens.accentText : tokens.textSecondary)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 6) {
                                    ForEach(board.shelfFiles) { item in
                                        HStack(spacing: 6) {
                                            ShelfDraggableRowLabel(
                                                item: item,
                                                tokens: tokens,
                                                onSingleClick: {
                                                    board.openShelfFile(item)
                                                },
                                                onDragStateChanged: { dragging in
                                                    board.isDraggingOut = dragging
                                                },
                                                onDragEnded: { succeeded in
                                                    if succeeded && settings.removeShelfAfterDrag {
                                                        board.removeShelfFile(item.id)
                                                    }
                                                }
                                            )

                                            Button {
                                                board.revealShelfFile(item)
                                            } label: {
                                                Image(systemName: "folder")
                                                    .font(.system(size: 10))
                                                    .foregroundColor(tokens.textSecondary)
                                            }
                                            .buttonStyle(.plain)
                                            .help("Tampilkan di Finder")
                                            .accessibilityLabel("Tampilkan di Finder")

                                            Button {
                                                board.removeShelfFile(item.id)
                                            } label: {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 10))
                                                    .foregroundColor(tokens.textSecondary)
                                            }
                                            .buttonStyle(.plain)
                                            .help("Keluarkan dari Shelf")
                                            .accessibilityLabel("Keluarkan dari Shelf")
                                        }
                                        .padding(6)
                                        .background(tokens.subtle)
                                        .cornerRadius(7)
                                    }
                                }
                                .padding(8)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(tokens.surface.cornerRadius(10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(
                            board.isDropTargetActive ? tokens.accentFill : tokens.border,
                            style: StrokeStyle(lineWidth: board.isDropTargetActive ? 1.8 : 1.2, dash: [5, 4])
                        )
                )
            }
            .frame(width: 245)
        }
    }

    private func pickFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            board.addShelfURLs(panel.urls)
        }
    }
}

// Native AppKit NSDraggingDestination container hosting SwiftUI content cleanly without Finder drop failure
private struct ShelfDropContainer<Content: View>: NSViewRepresentable {
    let isDropTargeted: Bool
    let isInternalDragActive: () -> Bool
    let onTargetedChanged: (Bool) -> Void
    let onDropFiles: ([URL]) -> Void
    @ViewBuilder let content: () -> Content

    func makeNSView(context: Context) -> ShelfDropHostingNSView<Content> {
        let view = ShelfDropHostingNSView(
            rootView: content(),
            isInternalDragActive: isInternalDragActive,
            onTargetedChanged: onTargetedChanged,
            onDropFiles: onDropFiles
        )
        return view
    }

    func updateNSView(_ nsView: ShelfDropHostingNSView<Content>, context: Context) {
        nsView.isInternalDragActive = isInternalDragActive
        nsView.onTargetedChanged = onTargetedChanged
        nsView.onDropFiles = onDropFiles
        nsView.hostingView.rootView = content()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ShelfDropHostingNSView<Content>, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 245, height: proposal.height ?? 130)
    }
}

private final class ShelfDropHostingNSView<Content: View>: NSView {
    let hostingView: NSHostingView<Content>
    var isInternalDragActive: () -> Bool
    var onTargetedChanged: (Bool) -> Void
    var onDropFiles: ([URL]) -> Void

    init(
        rootView: Content,
        isInternalDragActive: @escaping () -> Bool,
        onTargetedChanged: @escaping (Bool) -> Void,
        onDropFiles: @escaping ([URL]) -> Void
    ) {
        self.hostingView = NSHostingView(rootView: rootView)
        self.isInternalDragActive = isInternalDragActive
        self.onTargetedChanged = onTargetedChanged
        self.onDropFiles = onDropFiles
        super.init(frame: .zero)

        hostingView.frame = bounds
        hostingView.autoresizingMask = [.width, .height]
        addSubview(hostingView)
        registerForDraggedTypes(ShelfPasteboardHelper.supportedFileTypes)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isInternalDragActive(),
              !(sender.draggingSource is ShelfDraggableSourceNSView),
              ShelfPasteboardHelper.hasFileURLs(in: sender.draggingPasteboard) else {
            return []
        }
        DispatchQueue.main.async {
            self.onTargetedChanged(true)
        }
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isInternalDragActive(),
              !(sender.draggingSource is ShelfDraggableSourceNSView),
              ShelfPasteboardHelper.hasFileURLs(in: sender.draggingPasteboard) else {
            return []
        }
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        DispatchQueue.main.async {
            self.onTargetedChanged(false)
        }
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !isInternalDragActive() && ShelfPasteboardHelper.hasFileURLs(in: sender.draggingPasteboard)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = ShelfPasteboardHelper.extractFileURLs(from: sender.draggingPasteboard)
        DispatchQueue.main.async {
            self.onTargetedChanged(false)
            if !urls.isEmpty {
                self.onDropFiles(urls)
            }
        }
        return !urls.isEmpty
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        DispatchQueue.main.async {
            self.onTargetedChanged(false)
        }
    }
}

// Native AppKit NSDraggingSource for dragging files out to Finder/Slack/browsers and removing only after real drop
private struct ShelfDraggableRowLabel: NSViewRepresentable {
    let item: ShelfFileItem
    let tokens: HydraThemeTokens
    let onSingleClick: () -> Void
    let onDragStateChanged: (Bool) -> Void
    let onDragEnded: (Bool) -> Void

    func makeNSView(context: Context) -> ShelfDraggableSourceNSView {
        let view = ShelfDraggableSourceNSView(
            item: item,
            tokens: tokens,
            onSingleClick: onSingleClick,
            onDragStateChanged: onDragStateChanged,
            onDragEnded: onDragEnded
        )
        return view
    }

    func updateNSView(_ nsView: ShelfDraggableSourceNSView, context: Context) {
        nsView.update(
            item: item,
            tokens: tokens,
            onSingleClick: onSingleClick,
            onDragStateChanged: onDragStateChanged,
            onDragEnded: onDragEnded
        )
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ShelfDraggableSourceNSView, context: Context) -> CGSize? {
        let fitting = nsView.hostingView.fittingSize
        return CGSize(width: proposal.width ?? max(60, fitting.width), height: max(26, fitting.height))
    }
}

private final class ShelfDraggableSourceNSView: NSView, NSDraggingSource {
    private var item: ShelfFileItem
    private var onSingleClick: () -> Void
    private var onDragStateChanged: (Bool) -> Void
    private var onDragEnded: (Bool) -> Void
    fileprivate let hostingView: NSHostingView<AnyView>

    private var mouseDownPoint: NSPoint = .zero
    private var didBeginDrag = false

    init(
        item: ShelfFileItem,
        tokens: HydraThemeTokens,
        onSingleClick: @escaping () -> Void,
        onDragStateChanged: @escaping (Bool) -> Void,
        onDragEnded: @escaping (Bool) -> Void
    ) {
        self.item = item
        self.onSingleClick = onSingleClick
        self.onDragStateChanged = onDragStateChanged
        self.onDragEnded = onDragEnded
        self.hostingView = NSHostingView(rootView: AnyView(Self.makeLabelView(item: item, tokens: tokens)))
        super.init(frame: .zero)

        hostingView.frame = bounds
        hostingView.autoresizingMask = [.width, .height]
        addSubview(hostingView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(
        item: ShelfFileItem,
        tokens: HydraThemeTokens,
        onSingleClick: @escaping () -> Void,
        onDragStateChanged: @escaping (Bool) -> Void,
        onDragEnded: @escaping (Bool) -> Void
    ) {
        self.item = item
        self.onSingleClick = onSingleClick
        self.onDragStateChanged = onDragStateChanged
        self.onDragEnded = onDragEnded
        self.hostingView.rootView = AnyView(Self.makeLabelView(item: item, tokens: tokens))
    }

    private static func makeLabelView(item: ShelfFileItem, tokens: HydraThemeTokens) -> some View {
        HStack(spacing: 6) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                .resizable()
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.filename)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(tokens.textPrimary)
                    .lineLimit(1)
                Text(ByteCountFormatter.string(fromByteCount: item.byteSize, countStyle: .file))
                    .font(.system(size: 9))
                    .foregroundColor(tokens.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    // Intercept mouseDown/mouseDragged before child NSHostingView so Finder-style drag-out works everywhere on the row
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = event.locationInWindow
        didBeginDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !didBeginDrag else { return }
        let dx = event.locationInWindow.x - mouseDownPoint.x
        let dy = event.locationInWindow.y - mouseDownPoint.y
        guard hypot(dx, dy) >= 4.0 else { return }

        didBeginDrag = true
        let fileURL = URL(fileURLWithPath: item.path) as NSURL
        let draggingItem = NSDraggingItem(pasteboardWriter: fileURL)
        let icon = NSWorkspace.shared.icon(forFile: item.path)
        icon.size = NSSize(width: 34, height: 34)
        let localPt = convert(event.locationInWindow, from: nil)
        draggingItem.setDraggingFrame(
            NSRect(x: localPt.x - 17, y: localPt.y - 17, width: 34, height: 34),
            contents: icon
        )

        onDragStateChanged(true)
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        if !didBeginDrag {
            onSingleClick()
        }
        didBeginDrag = false
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .generic] : [.copy]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let succeeded = !operation.isEmpty
        DispatchQueue.main.async {
            self.onDragStateChanged(false)
            self.onDragEnded(succeeded)
        }
    }
}
