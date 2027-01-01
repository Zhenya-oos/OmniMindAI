import Foundation
import CryptoKit

struct CloudPreferences: Codable, Equatable {
    var values: [String: String]
    var updatedAt: Date
}
struct CloudSnapshot: Codable, Equatable {
    var sessions: [ChatSession] = []
    var deletedChats: [UUID: Date] = [:]
    var preferences: CloudPreferences? = nil
    var documents: [String: Data] = [:]

    func merged(with other: CloudSnapshot) -> CloudSnapshot {
        var result = self
        for (id, date) in other.deletedChats {
            result.deletedChats[id] = max(date, result.deletedChats[id] ?? .distantPast)
        }
        var chats: [UUID: ChatSession] = [:]
        for chat in sessions + other.sessions {
            guard result.deletedChats[chat.id] == nil else { continue }
            guard let existing = chats[chat.id] else { chats[chat.id] = chat; continue }
            var newest = chat.updatedAt > existing.updatedAt ? chat : existing
            var messages: [UUID: ChatMessage] = [:]
            for message in existing.messages + chat.messages {
                if let prior = messages[message.id] {
                    var newestMessage = prior.updatedAt >= message.updatedAt ? prior : message
                    var docByID: [UUID: GeneratedDocument] = [:]
                    for doc in (prior.generatedDocuments ?? []) + (message.generatedDocuments ?? []) {
                        if let old = docByID[doc.id], old.updatedAt >= doc.updatedAt { continue }
                        docByID[doc.id] = doc
                    }
                    if !docByID.isEmpty {
                        newestMessage.generatedDocuments = docByID.values.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
                    }
                    messages[message.id] = newestMessage
                } else { messages[message.id] = message }
            }
            newest.messages = messages.values.sorted { ($0.timestamp, $0.id.uuidString) < ($1.timestamp, $1.id.uuidString) }
            chats[chat.id] = newest
        }
        result.sessions = chats.values.sorted { ($0.updatedAt, $0.id.uuidString) > ($1.updatedAt, $1.id.uuidString) }
        if let remote = other.preferences, remote.updatedAt > (result.preferences?.updatedAt ?? .distantPast) { result.preferences = remote }
        result.documents.merge(other.documents) { local, _ in local }
        let names = Set(result.sessions.flatMap(\.messages).flatMap { $0.generatedDocuments ?? [] }.map(\.fileName))
        result.documents = result.documents.filter { names.contains($0.key) }
        return result
    }
    static func safeFileName(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") && !name.contains("\\") && !name.contains("\0")
    }
    func restoreDocuments() throws {
        for (name, data) in documents where Self.safeFileName(name) {
            let url = GeneratedDocument.documentsDirectory.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: url.path) { try data.write(to: url, options: .atomic) }
        }
    }
}
// A chat header, a message, preferences, a deletion marker, or the legacy migration marker.
// Binary objects are immutable and addressed by their SHA-256 inside the owner's private folder.
struct CloudRecordPayload: Codable, Equatable {
    var chat: ChatSession? = nil
    var chatID: UUID? = nil
    var message: ChatMessage? = nil
    var deletedAt: Date? = nil
    var preferences: CloudPreferences? = nil
    var files: [String: String]? = nil
    var migrated: Bool? = nil
}
struct CloudRecord: Codable {
    let record_key: String
    let revision: Int64
    let hash: String
    let payload: CloudRecordPayload
}
struct CloudRecordWrite: Encodable {
    let record_key: String
    let expected_revision: Int64
    let hash: String
    let payload: CloudRecordPayload
}
struct CloudBatch: Encodable { let changes: [CloudRecordWrite] }
struct LegacyCloudRow: Decodable { let payload: CloudSnapshot }
struct CloudIndexEntry {
    let revision: Int64
    let hash: String
}
struct CloudSyncCheckpoint {
    var cursor: Int64 = 0
    var index: [String: CloudIndexEntry] = [:]
}
struct CloudSyncResult {
    let snapshot: CloudSnapshot
    let checkpoint: CloudSyncCheckpoint
}
private struct PreparedCloudMessage {
    let source: ChatMessage
    let payload: CloudRecordPayload
    let hash: String
    let complete: Bool
}
private struct PendingCloudBlob {
    let hash: String
    let bytes: Data
}
private struct PreparedCloudPayload {
    let message: PreparedCloudMessage
    let blobs: [PendingCloudBlob]
}

@MainActor
final class CloudSyncService {
    let account: CloudAccountService
    private var owner: UUID?
    private var checkpoint = CloudSyncCheckpoint()
    private var knownBlobs = Set<String>()
    private var prepared: [UUID: PreparedCloudMessage] = [:]
    init(account: CloudAccountService) { self.account = account }

    private nonisolated static func chatKey(_ id: UUID) -> String { "chat:\(id.uuidString.lowercased())" }
    private nonisolated static func messageKey(_ chat: UUID, _ id: UUID) -> String { "message:\(chat.uuidString.lowercased()):\(id.uuidString.lowercased())" }
    private nonisolated static func digest(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
    private nonisolated static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
    private nonisolated static func recordHash(_ payload: CloudRecordPayload) throws -> String { try digest(encode(payload)) }
    private nonisolated static func validHash(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    private func check(_ isCurrent: () -> Bool) throws {
        try Task.checkCancellation()
        guard isCurrent() else { throw CancellationError() }
    }
    func invalidate() {
        owner = nil
        checkpoint = CloudSyncCheckpoint()
        knownBlobs.removeAll()
        prepared.removeAll()
    }
    private func resetIfNeeded(_ id: UUID) {
        guard owner != id else { return }
        invalidate()
        owner = id
    }
    // Commit the pull cursor only AFTER the caller has accepted the merged local state.
    func commit(_ result: CloudSyncResult, owner id: UUID) {
        guard owner == id else { return }
        checkpoint = result.checkpoint
    }
    private func path(_ hash: String, owner: UUID, authenticated: Bool) throws -> String {
        guard Self.validHash(hash) else { throw CloudFailure(message: "Некорректная ссылка на облачный файл") }
        return "/storage/v1/object/\(authenticated ? "authenticated/" : "")omni-private-files/\(owner.uuidString.lowercased())/\(hash)"
    }
    private func download(_ hash: String, owner: UUID, token: String) async throws -> Data {
        let bytes = try await account.request(try path(hash, owner: owner, authenticated: true), method: "GET", token: token, timeout: 180)
        let actual = await Task.detached(priority: .utility) { Self.digest(bytes) }.value
        guard actual == hash else { throw CloudFailure(message: "Нарушена целостность облачного файла") }
        knownBlobs.insert(hash)
        return bytes
    }
    private func upload(_ blob: PendingCloudBlob, owner: UUID, token: String) async throws {
        guard !knownBlobs.contains(blob.hash) else { return }
        do {
            _ = try await account.request(try path(blob.hash, owner: owner, authenticated: false), body: blob.bytes, token: token, contentType: "application/octet-stream", timeout: 180)
        } catch {
            // A previous attempt/device may have created the immutable object already.
            // Never ignore an upload error unless the existing object's hash verifies.
            try Task.checkCancellation()
            _ = try await download(blob.hash, owner: owner, token: token)
        }
        knownBlobs.insert(blob.hash)
    }
    private nonisolated static func prepare(_ message: ChatMessage, chat: UUID, known: Set<String>) throws -> PreparedCloudPayload {
        var stripped = message
        var refs: [String: String] = [:]
        var blobs: [PendingCloudBlob] = []
        var complete = true
        func add(_ bytes: Data, key: String) {
            let hash = digest(bytes)
            refs[key] = hash
            if !known.contains(hash) && !blobs.contains(where: { $0.hash == hash }) { blobs.append(PendingCloudBlob(hash: hash, bytes: bytes)) }
        }
        if let attachments = message.attachments {
            stripped.attachments = try attachments.map { attachment in
                let id = attachment.id.uuidString.lowercased()
                if attachment.hasBinary {
                    guard let bytes = attachment.binaryBytes else { throw CloudFailure(message: "Повреждено вложение \(attachment.fileName)") }
                    add(bytes, key: "binary:\(id)")
                }
                if let text = attachment.textContent { add(Data(text.utf8), key: "text:\(id)") }
                return ChatAttachment(id: attachment.id, fileName: attachment.fileName, mimeType: attachment.mimeType, base64Data: nil, textContent: nil, updatedAt: attachment.updatedAt)
            }
        }
        for doc in message.generatedDocuments ?? [] {
            guard CloudSnapshot.safeFileName(doc.fileName) else { throw CloudFailure(message: "Некорректное имя документа") }
            if doc.fileExists {
                try add(Data(contentsOf: doc.fileURL, options: .mappedIfSafe), key: "document:\(doc.id.uuidString.lowercased())")
            } else { complete = false }
        }
        let payload = CloudRecordPayload(chatID: chat, message: stripped, files: refs.isEmpty ? nil : refs)
        return PreparedCloudPayload(message: PreparedCloudMessage(source: message, payload: payload, hash: try recordHash(payload), complete: complete), blobs: blobs)
    }
    private func materialize(_ payload: CloudRecordPayload, local: ChatMessage?, owner: UUID, token: String, isCurrent: () -> Bool) async throws -> ChatMessage? {
        guard var message = payload.message else { return nil }
        let refs = payload.files ?? [:]
        for hash in refs.values {
            guard Self.validHash(hash) else { throw CloudFailure(message: "Некорректная ссылка на файл") }
            knownBlobs.insert(hash)
        }
        if let attachments = message.attachments {
            var restored: [ChatAttachment] = []
            for attachment in attachments {
                try check(isCurrent)
                let id = attachment.id.uuidString.lowercased()
                let existing = local?.attachments?.first { $0.id == attachment.id }
                var binary = attachment.base64Data
                var text = attachment.textContent
                if let hash = refs["binary:\(id)"] {
                    let matches = await Task.detached(priority: .utility) { existing?.binaryBytes.map { Self.digest($0) == hash } ?? false }.value
                    if matches, let existing, existing.textContent == nil, refs["text:\(id)"] == nil,
                       existing.updatedAt == attachment.updatedAt, existing.fileName == attachment.fileName, existing.mimeType == attachment.mimeType {
                        restored.append(existing)
                        continue
                    }
                    if matches { binary = existing?.base64Data }
                    else { binary = try await download(hash, owner: owner, token: token).base64EncodedString() }
                }
                if let hash = refs["text:\(id)"] {
                    let existingText = existing?.textContent
                    let matches = await Task.detached(priority: .utility) { existingText.map { Self.digest(Data($0.utf8)) == hash } ?? false }.value
                    if matches { text = existingText }
                    else {
                        let bytes = try await download(hash, owner: owner, token: token)
                        guard let decoded = String(data: bytes, encoding: .utf8) else { throw CloudFailure(message: "Повреждён текст вложения") }
                        text = decoded
                    }
                }
                restored.append(ChatAttachment(id: attachment.id, fileName: attachment.fileName, mimeType: attachment.mimeType, base64Data: binary, textContent: text, updatedAt: attachment.updatedAt))
            }
            message.attachments = restored
        }
        for doc in message.generatedDocuments ?? [] {
            try check(isCurrent)
            guard CloudSnapshot.safeFileName(doc.fileName) else { throw CloudFailure(message: "Некорректное имя документа") }
            guard let hash = refs["document:\(doc.id.uuidString.lowercased())"] else { continue }
            let url = doc.fileURL
            let matches = await Task.detached(priority: .utility) { (try? Data(contentsOf: url, options: .mappedIfSafe)).map { Self.digest($0) == hash } ?? false }.value
            if !matches {
                let bytes = try await download(hash, owner: owner, token: token)
                try check(isCurrent)
                try await Task.detached(priority: .utility) { try bytes.write(to: url, options: .atomic) }.value
            }
        }
        return message
    }
    private func push(_ rows: [CloudRecordWrite], token: String, isCurrent: () -> Bool) async throws -> Bool {
        guard !rows.isEmpty else { return true }
        try check(isCurrent)
        let data = try await Task.detached(priority: .utility) { try Self.encode(CloudBatch(changes: rows)) }.value
        try check(isCurrent)
        let result = try await account.request("/rest/v1/rpc/omni_write_records", body: data, token: token)
        return try JSONDecoder().decode(Bool.self, from: result)
    }
    // The index and cursor are in-memory only: a cold launch re-reads metadata and messages
    // in bounded pages, reusing verified local files. During a running session only deltas travel.
    func synchronize(_ original: CloudSnapshot, owner id: UUID, token: String, isCurrent: () -> Bool) async throws -> CloudSyncResult? {
        resetIfNeeded(id)
        try check(isCurrent)
        var next = checkpoint
        var pulled: [String: CloudRecord] = [:]
        while true {
            try check(isCurrent)
            let data = try await account.request("/rest/v1/omni_cloud_records?select=record_key,revision,hash,payload&revision=gt.\(next.cursor)&order=revision.asc&limit=100", method: "GET", token: token)
            let page = try await Task.detached(priority: .utility) { try JSONDecoder().decode([CloudRecord].self, from: data) }.value
            guard !page.isEmpty else { break }
            for row in page {
                guard row.revision > next.cursor else { throw CloudFailure(message: "Некорректная версия облачной записи") }
                next.cursor = row.revision
                next.index[row.record_key] = CloudIndexEntry(revision: row.revision, hash: row.hash)
                pulled[row.record_key] = row
            }
            // Always request the next page: the server may impose a lower row limit.
        }
        let rows = pulled.values.sorted { $0.revision < $1.revision }
        var local = original
        let migrationNeeded = next.index["migration"] == nil
        if migrationNeeded {
            try check(isCurrent)
            let data = try await account.request("/rest/v1/omni_cloud_state?select=payload", method: "GET", token: token, timeout: 180)
            if let legacy = try await Task.detached(priority: .utility, operation: { try JSONDecoder().decode([LegacyCloudRow].self, from: data).first }).value {
                local = local.merged(with: legacy.payload)
                try check(isCurrent)
                let restore = local
                try await Task.detached(priority: .utility) { try restore.restoreDocuments() }.value
                local.documents = [:]
            }
        }
        var headers = Dictionary(local.sessions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let localMessages = Dictionary(local.sessions.flatMap(\.messages).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var remote = CloudSnapshot()
        var touched = Set<UUID>()
        for row in rows {
            if let chat = row.payload.chat { headers[chat.id] = chat; touched.insert(chat.id) }
            if let chatID = row.payload.chatID, let date = row.payload.deletedAt { remote.deletedChats[chatID] = date }
            if let prefs = row.payload.preferences { remote.preferences = prefs }
        }
        // Clear all messages from the remote-side headers; local messages are merged once below.
        var changedMessages: [UUID: [ChatMessage]] = [:]
        for row in rows {
            try check(isCurrent)
            guard let chat = row.payload.chatID, let message = row.payload.message,
                  local.deletedChats[chat] == nil, remote.deletedChats[chat] == nil, headers[chat] != nil else { continue }
            touched.insert(chat)
            if let restored = try await materialize(row.payload, local: localMessages[message.id], owner: id, token: token, isCurrent: isCurrent) {
                changedMessages[chat, default: []].append(restored)
            }
        }
        for id in touched {
            guard var header = headers[id], remote.deletedChats[id] == nil else { continue }
            header.messages = changedMessages[id] ?? []
            remote.sessions.append(header)
        }
        // A server-side tombstone always wins. A message update is independent of its chat header.
        let localState = local
        let remoteState = remote
        let merged = rows.isEmpty ? localState : await Task.detached(priority: .utility) { localState.merged(with: remoteState) }.value
        try check(isCurrent)
        var pending: [CloudRecordWrite] = []
        var pendingSize = 0
        func enqueue(_ key: String, _ payload: CloudRecordPayload, hash precomputed: String? = nil) async throws -> Bool {
            try check(isCurrent)
            let hash = try precomputed ?? Self.recordHash(payload)
            let prior = next.index[key]
            guard prior?.hash != hash else { return true }
            let row = CloudRecordWrite(record_key: key, expected_revision: prior?.revision ?? 0, hash: hash, payload: payload)
            let size = try Self.encode(row).count
            if !pending.isEmpty && (pending.count >= 30 || pendingSize + size > 512_000) {
                guard try await push(pending, token: token, isCurrent: isCurrent) else { return false }
                pending.removeAll(keepingCapacity: true)
                pendingSize = 0
            }
            pending.append(row)
            pendingSize += size
            return true
        }
        for (chat, date) in merged.deletedChats {
            guard try await enqueue(Self.chatKey(chat), CloudRecordPayload(chatID: chat, deletedAt: date)) else { return nil }
        }
        if let prefs = merged.preferences {
            guard try await enqueue("preferences", CloudRecordPayload(preferences: prefs)) else { return nil }
        }
        var liveMessages = Set<UUID>()
        for chat in merged.sessions {
            try check(isCurrent)
            var header = chat
            header.messages = []
            guard try await enqueue(Self.chatKey(chat.id), CloudRecordPayload(chat: header)) else { return nil }
            for message in chat.messages {
                try check(isCurrent)
                liveMessages.insert(message.id)
                let item: PreparedCloudMessage
                if let cached = prepared[message.id], cached.source == message, cached.payload.chatID == chat.id, cached.complete {
                    item = cached
                } else {
                    let known = knownBlobs
                    let chatID = chat.id
                    let built = try await Task.detached(priority: .utility) { try Self.prepare(message, chat: chatID, known: known) }.value
                    for blob in built.blobs {
                        try check(isCurrent)
                        try await upload(blob, owner: id, token: token)
                    }
                    item = built.message
                    prepared[message.id] = item
                }
                guard try await enqueue(Self.messageKey(chat.id, message.id), item.payload, hash: item.hash) else { return nil }
            }
        }
        prepared = prepared.filter { liveMessages.contains($0.key) }
        guard try await push(pending, token: token, isCurrent: isCurrent) else { return nil }
        if migrationNeeded {
            // Mark only AFTER all legacy records and their blobs are uploaded successfully.
            let marker = CloudRecordPayload(migrated: true)
            let row = CloudRecordWrite(record_key: "migration", expected_revision: 0, hash: try Self.recordHash(marker), payload: marker)
            guard try await push([row], token: token, isCurrent: isCurrent) else { return nil }
        }
        try check(isCurrent)
        return CloudSyncResult(snapshot: merged, checkpoint: next)
    }
}
