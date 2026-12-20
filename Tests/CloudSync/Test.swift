import Foundation
@main struct Test {
    @MainActor static func run(_ service: CloudSyncService, _ local: CloudSnapshot, _ owner: UUID) async throws -> CloudSnapshot {
        for _ in 0..<4 {
            if let result = try await service.synchronize(local, owner: owner, token: "mock", isCurrent: { true }) {
                service.commit(result, owner: owner)
                return result.snapshot
            }
        }
        fatalError("unexpected repeated conflict")
    }
    @MainActor static func main() async throws {
        let server = MockServer(), uid = UUID()
        let a = CloudSyncService(account: CloudAccountService(server)), b = CloudSyncService(account: CloudAccountService(server))
        // Four independent 8 MB attachments: total exceeds former 25 MB account ceiling.
        var messages: [ChatMessage] = []
        for n in 1...4 {
            let bytes = Data(repeating: UInt8(n), count: 8_000_000)
            let att = ChatAttachment(fileName: "\(n).bin", mimeType: "application/octet-stream", base64Data: bytes.base64EncodedString(), textContent: "file \(n)")
            messages.append(ChatMessage(role: .user, content: "large \(n)", attachments: [att]))
        }
        for n in 0..<110 { messages.append(ChatMessage(role: .assistant, content: "text \(n)")) }
        let chat = ChatSession(title: "large history", messages: messages)
        let legacy = ChatSession(title: "legacy", messages: [ChatMessage(role:.user,content:"preserved")])
        server.legacy = CloudSnapshot(sessions: [legacy])
        server.conflict = true
        var local = try await run(a, CloudSnapshot(sessions:[chat]), uid)
        precondition(local.sessions.count == 2)
        precondition(server.blobs.values.reduce(0) { $0 + $1.count } > 25_000_000)
        precondition(server.rows.count == 118)
        let writes = server.writes, uploads = server.uploads
        local = try await run(a, local, uid)
        precondition(server.writes == writes && server.uploads == uploads)
        local = try await run(a, local, uid)
        precondition(server.writes == writes && server.uploads == uploads)
        var other = try await run(b, CloudSnapshot(), uid)
        precondition(other.sessions.first(where: {$0.id == chat.id})?.messages.count == 114)
        precondition(other.sessions.first(where: {$0.id == chat.id})?.messages.first?.attachments?.first?.base64Data != nil)
        precondition(server.writes == writes && server.uploads == uploads)
        let changed = ChatMessage(role:.user,content:"new on device B")
        let idx = other.sessions.firstIndex(where:{$0.id == chat.id})!
        other.sessions[idx].messages.append(changed); other.sessions[idx].updatedAt = Date()
        other = try await run(b,other,uid)
        precondition(server.writes == writes + 2)
        local = try await run(a,local,uid)
        precondition(local.sessions.first(where:{$0.id == chat.id})!.messages.contains(where:{$0.id == changed.id}))
        local.sessions.removeAll(where:{$0.id == chat.id}); local.deletedChats[chat.id] = Date()
        local = try await run(a,local,uid)
        other = try await run(b,other,uid)
        precondition(other.sessions.allSatisfy{$0.id != chat.id})
        precondition(server.rows.keys.allSatisfy{!$0.hasPrefix("message:\(chat.id.uuidString.lowercased()):")})
        print("PASS: >32 MB binary objects, 100-row pagination, legacy migration, retry, no redundant writes/uploads, two-device delta, tombstone")
    }
}
