"""Use production prompt builder and controller with fake transport, OS and catalogs."""
from pathlib import Path
import sys
out = Path(sys.argv[1])
root = Path("OmniMindAI")
source = Path("Vendor/LLM/Sources/LLM/LLM.swift").read_text()
swift = 'import Foundation\npublic typealias Token = Int32\npublic typealias Chat = (role: Role, content: String)\n'
swift += source[source.index("public enum ThinkingMode:"):source.index("/// A token used")]
swift += source[source.index("public enum Role {"):source.index("    public static func alpaca")] + '}\n'
source = (root/"Services/LocalLLMService.swift").read_text()
swift += source[source.index('private struct LocalOpening'):source.index('enum ModelDownloadPhase')].replace('private struct LocalOpening','struct LocalOpening')
(out/"Template.swift").write_text(swift)
source = (root/"ViewModels/AppViewModel.swift").read_text()
head = source[source.index("@MainActor\nfinal class AppViewModel"):source.index("    // MARK: - Чаты")]
head = head.replace(": ObservableObject","").replace("@Published ","")
extension = (root/"ViewModels/OmniAgent.swift").read_text()
extension = extension[extension.index("@MainActor"):]
# Never write test data to a user's application support folder.
extension = extension.replace("OmniStore(owner: owner)","OmniStore(owner: owner, directory: testRoot)").replace("OmniStore(owner: agentOwner)","OmniStore(owner: agentOwner, directory: testRoot)")
(out/"Controller.swift").write_text('''import Foundation
struct CloudFailure: Error { let message: String }
struct LocalLLMService {
    static let shared = Self()
    var isModelLoaded = false
}
struct ChatSession { struct Message { let id: UUID }; let id: UUID; var messages: [Message] = [] }
struct UIApplication {
    static let shared = Self()
    func registerForRemoteNotifications() {}
}
struct UNUserNotificationCenter {
    enum Choice { case alert, sound }
    static func current() -> Self { Self() }
    func requestAuthorization(options: [Choice]) async throws -> Bool { true }
}
@MainActor enum OmniNotifications {
    static var onTap: (() -> Void)?
    static var onToken: ((String?) -> Void)?
    static var pendingOpen = false
    static func rebuild(_ state: OmniState, onError: @escaping () -> Void) {}
}
enum AnyModelCatalog {
    static func visionSupport(_ id: String) -> Bool? { true }
    static func isConfirmedFree(_ id: String) -> Bool { id == "free" }
}
struct RouterPricingRegistry {
    static let shared = Self()
    func vision(_ id: String) -> Bool? { true }
    func free(_ id: String) -> Bool? { id != "paid" }
    func requiresConsent(_ id: String) -> Bool { id == "variable" }
}
@MainActor final class Network {
    var calls: [[String:Any]] = []
    var response = #"{"jobs":[],"paused":false}"#
    var callback: (() -> Void)?
    func accessToken() async throws -> String { "mock" }
    func request(_ path: String, body: Data, token: String) async throws -> Data {
        calls.append(try JSONSerialization.jsonObject(with: body) as! [String:Any])
        callback?()
        return Data(response.utf8)
    }
}
''' + head + '''
    var agentToast: AgentToast?
    var agentQuestion: (chat:UUID,line:String)?
    var inputText = ""
    var activeAccountID: UUID?
    var cloudEnabled = false, cloudBusy = false
    var sessions: [ChatSession] = []
    var deletedChats = [UUID:Date]()
    var visited: UUID?
    func selectChat(_ session: ChatSession) { visited = session.id }
    let testRoot = URL(fileURLWithPath:CommandLine.arguments[1])
    let cloudAccount = Network()
    func isRouterModel(_ id:String) -> Bool { id != "free" }
    func isChatModelAvailable(_ id:String) -> Bool { id != "missing" }
}
''' + extension)
