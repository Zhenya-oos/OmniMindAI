import Foundation

struct StudioHistoryItem: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let createdAt: Date
    let model: String
    let isVideo: Bool
    var fileName: String { id.uuidString + (isVideo ? ".mp4" : ".png") }
}

/// Local-only media library. Each account (including guest) has a separate folder.
/// No prompts, API keys or provider URLs are written to the index.
struct MediaHistoryStore: Sendable {
    let root: URL
    init(root: URL, owner: UUID?) {
        self.root = root.appendingPathComponent(owner?.uuidString ?? "guest", isDirectory: true)
    }
    private var index: URL { root.appendingPathComponent("index.json") }
    func url(for item: StudioHistoryItem) -> URL { root.appendingPathComponent(item.fileName) }
    func load() -> [StudioHistoryItem] {
        guard let data = try? Data(contentsOf: index), let items = try? JSONDecoder().decode([StudioHistoryItem].self, from: data) else { return [] }
        return items.filter { FileManager.default.fileExists(atPath: url(for: $0).path) }
    }
    private func persist(_ items: [StudioHistoryItem]) throws {
        try JSONEncoder().encode(items).write(to: index, options: .atomic)
    }
    func add(model: String, image: Data? = nil, video: URL? = nil) throws -> StudioHistoryItem {
        guard (image != nil) != (video != nil) else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Generated media can be exported explicitly; don't duplicate it in iCloud backup.
        var dir = root; var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        let item = StudioHistoryItem(id: UUID(), createdAt: Date(), model: model, isVideo: video != nil)
        let target = url(for: item)
        do {
            if let image { try image.write(to: target, options: .atomic) }
            if let video { try FileManager.default.copyItem(at: video, to: target) }
            // Load before writing the new index; the unindexed target is ignored.
            try persist([item] + load())
            return item
        } catch { try? FileManager.default.removeItem(at: target); throw error }
    }
    func remove(_ item: StudioHistoryItem) throws {
        if FileManager.default.fileExists(atPath: url(for: item).path) { try FileManager.default.removeItem(at: url(for: item)) }
        try persist(load().filter { $0.id != item.id })
    }
}
