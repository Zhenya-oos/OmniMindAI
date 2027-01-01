"""Use real storage and draft methods in a temporary sandbox without iOS UI."""
from pathlib import Path
import sys
vm=Path('OmniMindAI/ViewModels/AppViewModel.swift').read_text()
state=vm[vm.index('    @Published var sessions:'):vm.index('    @Published var pendingAnswerExport:')]
methods=vm[vm.index('    func loadSessions()'):vm.index('    private func currentCloudPreferences()')]
Path(sys.argv[1],'Sessions.swift').write_text('''import Foundation
@MainActor final class SessionTest {
    var sessionsFileURL: URL { URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("history.json") }
    var inputText = ""
    var pendingAttachments: [ChatAttachment] = []
    var pendingAnswerExport: Int?
    var chatAlertMessage: String?
    var cloudGeneration = 0
    var deletedChats: [UUID:Date] = [:]
    var streamingSessionID: UUID?
    var cancelled = false
    var isSending = false
    var recentSearch: String?
    var lastWebQueries = [String]()
    func forgetChat(_ id: UUID) {}
    func clearSuggestions(for id: UUID) {}
    func saveCloudMetadata() {}
    func cancelGeneration() { cancelled = true; resolveImageRequest(false) }
    func drain() { sessionWriteQueue.sync {} }
    func ask() async -> Bool { await confirmImage("test") }
''' + state.replace('@Published ','') + methods + '}')
for name in ['.github/workflows/build-ipa.yml','codemagic.yaml']:
 cfg=Path(name).read_text()
 for script in Path('Tests').glob('*/run.sh'):
  assert 'bash '+str(script) in cfg,(name,script)
assert 'guard blockedHistory == nil, cloudEnabled' in vm
assert 'guard await confirmImage(' in vm
assert 'if geminiResult.fileRequests.isEmpty,' in vm
assert 'try Task.checkCancellation()' in vm[vm.index('for req in geminiResult.fileRequests'):vm.index('if geminiResult.fileRequests.isEmpty')]
