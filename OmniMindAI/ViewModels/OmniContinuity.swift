import Foundation

@MainActor
extension AppViewModel {
    var historyCandidates: [ChatSession] {
        agent.options.eligible(sessions,temporary:temporaryID,deleted:Set(deletedChats.keys))
    }
    func isExcluded(_ id: UUID) -> Bool { agent.options.excludedChats?.contains(id) == true }

    func forgetChat(_ id: UUID) {
        historyIndex = OmniHistory()
        var next = agent
        next.book.forgetSources([id])
        next.options.excludedChats?.removeAll { $0 == id }
        if next != agent { agent = next }
    }
    func includeChat(_ id: UUID, include: Bool) {
        guard persistentSessions.contains(where:{ $0.id == id }) else { return }
        var next = agent
        var ids = Set(next.options.excludedChats ?? [])
        if include { ids.remove(id) }
        else {
            ids.insert(id)
            next.book.forgetSources([id])
            next.reminders.removeAll { $0.suggestion && $0.chat == id }
            next.notices.removeAll { $0.suggestion && $0.chat == id }
        }
        next.options.excludedChats = ids.sorted { $0.uuidString < $1.uuidString }
        agent = next
        historyIndex = OmniHistory()
    }
    func sourcesFor(_ message: ChatMessage) -> [ChatSession] {
        guard let ids = message.recalledChats, !isTemporary, agent.options.personal else { return [] }
        return ids.compactMap { id in
            sessions.first { $0.id == id && deletedChats[id] == nil && !isExcluded(id) }
        }
    }
}
