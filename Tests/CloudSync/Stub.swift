import Foundation
// CryptoKit is not available on Linux. Only this test shim substitutes a stable digest.
// Real iOS sources import CryptoKit and use SHA256, not this implementation.
enum SHA256 {
    static func hash(data: Data) -> [UInt8] {
        var a: UInt64 = 14695981039346656037
        var b: UInt64 = 1099511628211
        for x in data { a = (a ^ UInt64(x)) &* 1099511628211; b = (b &+ UInt64(x)) &* 31 }
        return [a,b,a ^ b,a &+ b].flatMap { v in (0..<8).map { UInt8(truncatingIfNeeded: v >> ($0*8)) } }
    }
}
struct CloudFailure: LocalizedError { let message: String; var errorDescription: String? { message } }
@MainActor final class MockServer {
    var rows: [String: CloudRecord] = [:]
    var revision: Int64 = 0
    var blobs: [String: Data] = [:]
    var legacy: CloudSnapshot? = nil
    var writes = 0
    var uploads = 0
    var downloads = 0
    var conflict = false
}
private struct Batch: Decodable { let changes: [Change] }
private struct Change: Decodable { let record_key: String; let expected_revision: Int64; let hash: String; let payload: CloudRecordPayload }
private struct Legacy: Encodable { let payload: CloudSnapshot }
@MainActor final class CloudAccountService {
    let server: MockServer
    init(_ server: MockServer) { self.server = server }
    func request(_ path: String, method: String = "POST", body: Data? = nil, token: String? = nil, contentType: String = "application/json", timeout: TimeInterval = 35) async throws -> Data {
        let enc = JSONEncoder()
        if path.contains("/omni_cloud_records?") {
            let cursor = Int64(path.components(separatedBy: "revision=gt.")[1].components(separatedBy: "&")[0])!
            let page = server.rows.values.filter { $0.revision > cursor }.sorted { $0.revision < $1.revision }.prefix(100)
            return try enc.encode(Array(page))
        }
        if path.contains("/omni_cloud_state?") { return try enc.encode(server.legacy.map { [Legacy(payload:$0)] } ?? []) }
        if path.contains("/rpc/omni_write_records") {
            let changes = try JSONDecoder().decode(Batch.self, from: body!).changes
            precondition(changes.count <= 30)
            if server.conflict { server.conflict = false; return try enc.encode(false) }
            for change in changes {
                if (server.rows[change.record_key]?.revision ?? 0) != change.expected_revision { return try enc.encode(false) }
                if change.record_key.hasPrefix("message:") {
                    let parent = "chat:" + change.record_key.split(separator: ":")[1]
                    if server.rows[parent]?.payload.deletedAt != nil { return try enc.encode(false) }
                }
            }
            for c in changes {
                server.revision += 1
                server.writes += 1
                server.rows[c.record_key] = CloudRecord(record_key: c.record_key, revision: server.revision, hash: c.hash, payload: c.payload)
                if c.payload.deletedAt != nil, let id = c.payload.chatID {
                    let prefix = "message:\(id.uuidString.lowercased()):"
                    server.rows = server.rows.filter { !$0.key.hasPrefix(prefix) }
                }
            }
            return try enc.encode(true)
        }
        if path.contains("/storage/v1/object/") {
            let key = path.split(separator: "/").last.map(String.init)!
            if method == "GET" {
                guard let bytes = server.blobs[key] else { throw CloudFailure(message: "missing blob") }
                server.downloads += 1; return bytes
            }
            guard server.blobs[key] == nil else { throw CloudFailure(message: "duplicate") }
            server.blobs[key] = body!; server.uploads += 1; return Data()
        }
        fatalError(path)
    }
}
