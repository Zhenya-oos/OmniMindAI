import Foundation

struct OmniStore {
    let path: URL
    init(owner: UUID?, directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]) {
        path = directory.appendingPathComponent("omni5", isDirectory: true)
            .appendingPathComponent((owner?.uuidString ?? "guest") + ".json")
    }
    func load() throws -> OmniState {
        do { return try JSONDecoder().decode(OmniState.self, from: Data(contentsOf: path)) }
        catch let err as CocoaError where err.code == .fileReadNoSuchFile { return OmniState() }
    }
    func save(_ value: OmniState) throws {
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = try JSONEncoder().encode(value)
        #if os(iOS)
        try bytes.write(to: path, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try bytes.write(to: path, options: .atomic)
        #endif
    }
}

struct OmniJob: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var topic: String
    var due: Double
    var cadence: Int
    var state: String
    var report: String?
    var problem: String?
    var ran: Double?
    var changed: Double?
    var label: String {
        switch state {
        case "running": return "Поиск"
        case "paused": return "На паузе"
        case "done": return "Готово"
        case "error": return "Ошибка"
        default: return "По расписанию"
        }
    }
}
struct OmniSchedule: Decodable, Equatable {
    var paused = false
    var jobs: [OmniJob] = []
}
struct OmniSyncReply: Codable {
    let rev: Int
    let items: [OmniFact]
    let written: Bool
}

@MainActor
enum OmniSync {
    // Re-read local state after every suspension. No stale full-snapshot overwrite.
    static func reconcile(read: () throws -> [OmniFact], apply: ([OmniFact]) -> Void,
                          exchange: (Int?, [OmniFact]?) async throws -> OmniSyncReply) async throws {
        var remote = try await exchange(nil, nil)
        for _ in 0..<4 {
            try Task.checkCancellation()
            let local = try read()
            let merged = OmniNotebook.merge(local, remote.items)
            if local != merged { apply(merged) }
            // The consumer may tombstone sources that were deleted while offline.
            let applied = try read()
            guard applied == merged else {
                if applied == local { throw CocoaError(.fileWriteUnknown) }
                continue
            }
            if remote.items == merged { return }
            remote = try await exchange(remote.rev, merged)
        }
        throw CocoaError(.fileWriteUnknown)
    }
}
