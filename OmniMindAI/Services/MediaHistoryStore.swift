import Foundation

struct StudioHistoryItem: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let createdAt: Date
    let model: String
    let isVideo: Bool
    var favorite: Bool? = nil
    var prompt: String? = nil
    var ratio: String? = nil
    var quality: String? = nil
    var fileName: String { id.uuidString + (isVideo ? ".mp4" : ".png") }
}

/// Local-only media library. Each account (including guest) has a separate folder.
/// No API keys or provider URLs are written to the index.
struct MediaHistoryStore: Sendable {
    let root: URL
    init(root: URL, owner: UUID?) {
        self.root = root.appendingPathComponent(owner?.uuidString ?? "guest", isDirectory: true)
    }
    private var index: URL { root.appendingPathComponent("index.json") }
    func url(for item: StudioHistoryItem) -> URL { root.appendingPathComponent(item.fileName) }
    func load() -> [StudioHistoryItem] {
        let fm = FileManager.default
        if let data = try? Data(contentsOf: index),
           let items = try? JSONDecoder().decode([StudioHistoryItem].self, from: data) {
            return items.filter { fm.fileExists(atPath: url(for: $0).path) }
        }
        let files = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return files.compactMap { file -> StudioHistoryItem? in
            guard ["png", "mp4"].contains(file.pathExtension), let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) else { return nil }
            let time = (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return StudioHistoryItem(id: id, createdAt: time, model: "Восстановлено", isVideo: file.pathExtension == "mp4")
        }.sorted { $0.createdAt > $1.createdAt }
    }
    private func persist(_ items: [StudioHistoryItem]) throws {
        if FileManager.default.fileExists(atPath: index.path) {
            let bytes = try Data(contentsOf: index)
            if (try? JSONDecoder().decode([StudioHistoryItem].self, from: bytes)) == nil {
                try bytes.write(to: index.appendingPathExtension("backup-\(UUID().uuidString)"), options: .atomic)
            }
        }
        try JSONEncoder().encode(items).write(to: index, options: .atomic)
    }
    func toggle(_ id: UUID) throws {
        var items = load()
        guard let i = items.firstIndex(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        let wasFavorite = items[i].favorite == true
        items[i].favorite = !wasFavorite
        try persist(items)
    }
    func add(model: String, image: Data? = nil, video: URL? = nil, prompt:String? = nil, ratio:String? = nil, quality:String? = nil) throws -> StudioHistoryItem {
        guard (image != nil) != (video != nil) else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Generated media can be exported explicitly; don't duplicate it in iCloud backup.
        var dir = root; var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        let item = StudioHistoryItem(id: UUID(), createdAt: Date(), model: model, isVideo: video != nil, prompt:prompt.map { String($0.prefix(8000)) }, ratio:ratio, quality:quality)
        let previous = load()
        let target = url(for: item)
        do {
            if let image { try image.write(to: target, options: .atomic) }
            if let video { try FileManager.default.copyItem(at: video, to: target) }
            try persist([item] + previous)
            return item
        } catch { try? FileManager.default.removeItem(at: target); throw error }
    }
    func remove(_ item: StudioHistoryItem) throws {
        if FileManager.default.fileExists(atPath: url(for: item).path) { try FileManager.default.removeItem(at: url(for: item)) }
        try persist(load().filter { $0.id != item.id })
    }
}
