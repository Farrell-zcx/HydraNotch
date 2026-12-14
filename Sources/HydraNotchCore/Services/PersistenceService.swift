import Foundation

public final class PersistenceService {
    public let baseDirectory: URL
    public let clipboardImagesDirectory: URL

    public init(baseDirectory: URL? = nil) {
        if let custom = baseDirectory {
            self.baseDirectory = custom
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            self.baseDirectory = appSupport.appendingPathComponent("HydraNotch", isDirectory: true)
        }
        self.clipboardImagesDirectory = self.baseDirectory.appendingPathComponent("clipboard-images", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.baseDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: self.clipboardImagesDirectory, withIntermediateDirectories: true)
    }

    public func save<T: Encodable>(_ value: T, filename: String) {
        let url = baseDirectory.appendingPathComponent(filename)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public func load<T: Decodable>(_ type: T.Type, filename: String) -> T? {
        let url = baseDirectory.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }
}
