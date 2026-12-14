import AppKit
import SwiftUI
import UniformTypeIdentifiers

public struct BoardShelfTabView: View {
    @ObservedObject public var board: ClipboardShelfService
    public let settings: AppSettings
    public let tokens: HydraThemeTokens

    @State private var searchQuery: String = ""
    @State private var copiedID: UUID?
    @State private var isDropTargeted = false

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

            // Right: File Drop Shelf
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

                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(
                            isDropTargeted ? tokens.accentFill : tokens.border,
                            style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])
                        )
                        .background(tokens.surface.cornerRadius(10))

                    if board.shelfFiles.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "tray.and.arrow.down")
                                .font(.system(size: 20))
                                .foregroundColor(tokens.textSecondary)
                            Text("Seret file dari Finder ke sini")
                                .font(.system(size: 11))
                                .foregroundColor(tokens.textSecondary)
                        }
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 6) {
                                ForEach(board.shelfFiles) { item in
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
                                        .onTapGesture {
                                            board.openShelfFile(item)
                                        }

                                        Button {
                                            board.revealShelfFile(item)
                                        } label: {
                                            Image(systemName: "folder")
                                                .font(.system(size: 10))
                                                .foregroundColor(tokens.textSecondary)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Tampilkan di Finder")

                                        Button {
                                            board.removeShelfFile(item.id)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 10))
                                                .foregroundColor(tokens.textSecondary)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Keluarkan dari Shelf")
                                    }
                                    .padding(6)
                                    .background(tokens.subtle)
                                    .cornerRadius(7)
                                    .onDrag {
                                        if settings.removeShelfAfterDrag {
                                            let itemID = item.id
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                                board.removeShelfFile(itemID)
                                            }
                                        }
                                        return NSItemProvider(object: URL(fileURLWithPath: item.path) as NSURL)
                                    }
                                }
                            }
                            .padding(8)
                        }
                    }
                }
                .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
                    for provider in providers {
                        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                            if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                                DispatchQueue.main.async {
                                    board.addShelfURL(url)
                                }
                            } else if let url = item as? URL {
                                DispatchQueue.main.async {
                                    board.addShelfURL(url)
                                }
                            }
                        }
                    }
                    return true
                }
            }
            .frame(width: 225)
        }
    }

    private func pickFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for url in panel.urls {
                board.addShelfURL(url)
            }
        }
    }
}
