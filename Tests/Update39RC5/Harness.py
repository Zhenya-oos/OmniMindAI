"""Compile the real export dispatch and file methods with in-memory chats and no UI."""
from pathlib import Path
import sys
vm=Path('OmniMindAI/ViewModels/AppViewModel.swift').read_text()
methods=vm[vm.index('    func selectAnswerForExport'):vm.index('    // MARK: - Работа с вложениями')]
flow=vm[vm.index('        if attachmentsToSend.isEmpty,\n           let format = AnswerExport'):vm.index('        let generatedImages = mediaHistory')]
Path(sys.argv[1],'Harness.swift').write_text('''import Foundation
struct HapticSoundService {
    static let shared = HapticSoundService()
    func receiveMessage() {}
    func success() {}
    func error() {}
}
@MainActor final class Harness {
    var sessions: [ChatSession] = []
    var currentSessionID = UUID()
    var currentMessages: [ChatMessage] { sessions.first(where: { $0.id == currentSessionID })?.messages ?? [] }
    var pendingAnswerExport: AnswerExport?
    var chatAlertMessage: String?
    var isSending = false
    var cloudBusy = false
    var councilStatusText: String?
    var activeAccountID: UUID?
    func saveSessions() {}
    func appendMessage(_ msg: ChatMessage, to session: UUID) {
        let i = sessions.firstIndex { $0.id == session }!
        sessions[i].messages.append(msg)
    }
''' + methods + '''
    @discardableResult func send(_ text: String) async -> String? {
        let requestedDocFormat = DocumentExportService.detectRequestedFormat(in: text)
        let answerID = UUID()
        let targetSessionID = currentSessionID
        let overrideText: String? = nil
        let attachmentsToSend: [ChatAttachment] = []
        let hasProject = false
        appendMessage(ChatMessage(role:.user,content:text),to:targetSessionID)
        let mediaHistory = currentMessages
''' + flow + '''
        fatalError("Export incorrectly reached network branch")
    }
}
''')
