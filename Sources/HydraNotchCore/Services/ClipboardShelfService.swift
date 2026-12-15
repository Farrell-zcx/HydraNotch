import AppKit
import Combine
import Foundation

@MainActor
public final class ClipboardShelfService: ObservableObject {
    @Published public var clipboardItems: [ClipboardEntry] = []
    @Published public var shelfFiles: [ShelfFileItem] = []
    @Published public var isDropTargetActive: Bool = false
    @Published public var isDraggingOut: Bool = false

    private let persistence: PersistenceService
    private let clipboardFilename = "clipboard.json"
    private let shelfFilename = "shelf.json"
    private var lastChangeCount: Int
    private var timer: Timer?
    private let maxClipboardEntries = 60

    public init(persistence: PersistenceService) {
        self.persistence = persistence
        self.lastChangeCount = NSPasteboard.general.changeCount
        self.clipboardItems = persistence.load([ClipboardEntry].self, filename: clipboardFilename) ?? []
        self.shelfFiles = (persistence.load([ShelfFileItem].self, filename: shelfFilename) ?? [])
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    public func start() {
        timer?.invalidate()
        let t = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollPasteboard()
            }
        }
        t.tolerance = 0.5
        timer = t
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    public func pollPasteboard() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount

        if let str = pb.string(forType: .string)?.trimmingCharacters(in: .newlines),
           !str.isEmpty {
            addTextEntry(str)
            return
        }

        if let img = NSImage(pasteboard: pb),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            addImageEntry(png: png, size: img.size)
        }
    }

    public func addTextEntry(_ text: String) {
        if let existingIdx = clipboardItems.firstIndex(where: { $0.kind == .text && $0.fullText == text }) {
            let entry = clipboardItems.remove(at: existingIdx)
            clipboardItems.insert(entry, at: 0)
        } else {
            let preview = text.replacingOccurrences(of: "\n", with: " ").prefix(140)
            let entry = ClipboardEntry(kind: .text, textPreview: String(preview), fullText: text)
            clipboardItems.insert(entry, at: 0)
        }
        trimAndPersistClipboard()
    }

    private func addImageEntry(png: Data, size: CGSize) {
        let filename = "\(UUID().uuidString).png"
        let url = persistence.clipboardImagesDirectory.appendingPathComponent(filename)
        guard (try? png.write(to: url, options: .atomic)) != nil else { return }
        let label = "Gambar \(Int(size.width)) x \(Int(size.height))"
        let entry = ClipboardEntry(kind: .image, textPreview: label, fullText: nil, imageFilename: filename)
        clipboardItems.insert(entry, at: 0)
        trimAndPersistClipboard()
    }

    public func copyToPasteboard(_ entry: ClipboardEntry) {
        let pb = NSPasteboard.general
        pb.clearContents()
        switch entry.kind {
        case .text:
            if let full = entry.fullText {
                pb.setString(full, forType: .string)
            }
        case .image:
            if let imgName = entry.imageFilename {
                let url = persistence.clipboardImagesDirectory.appendingPathComponent(imgName)
                if let img = NSImage(contentsOf: url) {
                    pb.writeObjects([img])
                }
            }
        }
        lastChangeCount = pb.changeCount
    }

    public func imageForEntry(_ entry: ClipboardEntry) -> NSImage? {
        guard entry.kind == .image, let name = entry.imageFilename else { return nil }
        let url = persistence.clipboardImagesDirectory.appendingPathComponent(name)
        return NSImage(contentsOf: url)
    }

    public func togglePin(_ id: UUID) {
        guard let idx = clipboardItems.firstIndex(where: { $0.id == id }) else { return }
        clipboardItems[idx].isPinned.toggle()
        sortAndPersistClipboard()
    }

    public func deleteClipboardItem(_ id: UUID) {
        if let idx = clipboardItems.firstIndex(where: { $0.id == id }) {
            let entry = clipboardItems.remove(at: idx)
            if let imgName = entry.imageFilename {
                let url = persistence.clipboardImagesDirectory.appendingPathComponent(imgName)
                try? FileManager.default.removeItem(at: url)
            }
            persistence.save(clipboardItems, filename: clipboardFilename)
        }
    }

    public func clearUnpinnedClipboard() {
        let removed = clipboardItems.filter { !$0.isPinned }
        for entry in removed {
            if let imgName = entry.imageFilename {
                try? FileManager.default.removeItem(at: persistence.clipboardImagesDirectory.appendingPathComponent(imgName))
            }
        }
        clipboardItems.removeAll { !$0.isPinned }
        persistence.save(clipboardItems, filename: clipboardFilename)
    }

    public func addShelfURL(_ url: URL) {
        let resolvedURL = ((url as NSURL).filePathURL ?? url).standardizedFileURL
        let path = resolvedURL.path
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return }
        if shelfFiles.contains(where: { $0.path == path }) { return }
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        shelfFiles.insert(ShelfFileItem(path: path, filename: resolvedURL.lastPathComponent, byteSize: size), at: 0)
        persistence.save(shelfFiles, filename: shelfFilename)
    }

    public func addShelfURLs(_ urls: [URL]) {
        for url in urls {
            addShelfURL(url)
        }
    }

    public func removeShelfFile(_ id: UUID) {
        shelfFiles.removeAll { $0.id == id }
        persistence.save(shelfFiles, filename: shelfFilename)
    }

    public func clearShelfFiles() {
        shelfFiles.removeAll()
        persistence.save(shelfFiles, filename: shelfFilename)
    }

    public func revealShelfFile(_ item: ShelfFileItem) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
    }

    public func openShelfFile(_ item: ShelfFileItem) {
        NSWorkspace.shared.open(URL(fileURLWithPath: item.path))
    }

    public func copyShelfFileToPasteboard(_ item: ShelfFileItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([URL(fileURLWithPath: item.path) as NSURL])
        lastChangeCount = pb.changeCount
    }

    private func trimAndPersistClipboard() {
        while clipboardItems.count > maxClipboardEntries {
            if let lastUnpinnedIdx = clipboardItems.lastIndex(where: { !$0.isPinned }) {
                let removed = clipboardItems.remove(at: lastUnpinnedIdx)
                if let imgName = removed.imageFilename {
                    try? FileManager.default.removeItem(at: persistence.clipboardImagesDirectory.appendingPathComponent(imgName))
                }
            } else {
                break
            }
        }
        sortAndPersistClipboard()
    }

    private func sortAndPersistClipboard() {
        clipboardItems.sort { a, b in
            if a.isPinned != b.isPinned { return a.isPinned && !b.isPinned }
            return a.createdAt > b.createdAt
        }
        persistence.save(clipboardItems, filename: clipboardFilename)
    }
}

public enum ShelfPasteboardHelper {
    public static let filenamesPasteboardType = NSPasteboard.PasteboardType("NSFilenamesPboardType")

    public static var supportedFileTypes: [NSPasteboard.PasteboardType] {
        [.fileURL, filenamesPasteboardType, .URL]
    }

    public static func hasFileURLs(in pasteboard: NSPasteboard) -> Bool {
        if let types = pasteboard.types {
            if types.contains(.fileURL) || types.contains(filenamesPasteboardType) {
                return true
            }
        }
        return !extractFileURLs(from: pasteboard).isEmpty
    }

    public static func extractFileURLs(from pasteboard: NSPasteboard) -> [URL] {
        var collected: [URL] = []
        var seenPaths: Set<String> = []

        func appendIfFile(_ rawURL: URL) {
            let resolved = ((rawURL as NSURL).filePathURL ?? rawURL).standardizedFileURL
            guard resolved.isFileURL else { return }
            let path = resolved.path
            guard !path.isEmpty, FileManager.default.fileExists(atPath: path), !seenPaths.contains(path) else {
                return
            }
            seenPaths.insert(path)
            collected.append(resolved)
        }

        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] {
            for url in urls {
                appendIfFile(url)
            }
        }

        if let filenames = pasteboard.propertyList(forType: filenamesPasteboardType) as? [String] {
            for path in filenames {
                appendIfFile(URL(fileURLWithPath: path))
            }
        }

        if collected.isEmpty, let items = pasteboard.pasteboardItems {
            for item in items {
                if let str = item.string(forType: .fileURL) ?? item.string(forType: .URL),
                   let url = URL(string: str) {
                    appendIfFile(url)
                } else if let data = item.data(forType: .fileURL),
                          let url = URL(dataRepresentation: data, relativeTo: nil) {
                    appendIfFile(url)
                }
            }
        }

        return collected
    }
}
