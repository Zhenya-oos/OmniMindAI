from pathlib import Path
import sys
vm=Path('OmniMindAI/ViewModels/AppViewModel.swift').read_text()
a=vm.index('        let cloudTurn = executionMode != .local')
b=vm.index('        let turn = actionsEnabled ?',a)
body=vm[a:b]
Path(sys.argv[1],'Integration.swift').write_text('''import Foundation
@MainActor final class AppViewModel {
    var sessions: [ChatSession] = []
    var agent = OmniState()
    let agentEpoch = UUID()
    var historyIndex = OmniHistory()
    var temporaryID: UUID?
    var deletedChats = [UUID:Date]()
    var persistentSessions: [ChatSession] { sessions.filter { $0.id != temporaryID } }
    var isTemporary: Bool { temporaryID != nil }
    var userProfile = "Manual profile"
    enum Mode { case local, cloud, council }
    func prepare(_ text:String, _ executionMode:Mode, _ targetSessionID:UUID) async -> (String,String,[UUID])? {
        let temporary = isTemporary
        let agentReady = true, hasProject = false, actionsEnabled = !temporary
        let turnEpoch = agentEpoch, archiveOwner = UUID(), activeAccountID = archiveOwner
        let targetHistory = [ChatMessage(role:.user,content:text)]
''' + body + '''
        return (identity,profile,recalled)
    }
}''')
for path in ['let architectResult =','let criticResult =','let synthesis =']:
 assert 'guard contextIsCurrent() else { return nil }' in vm[vm.index(path)-95:vm.index(path)]
assert 'CloudSnapshot(sessions: persistentSessions.filter' in vm
assert 'let guestChats = wasGuest ? persistentSessions.filter' in vm
assert vm.count('recalledChats: recalled.isEmpty ? nil : recalled') == 3
