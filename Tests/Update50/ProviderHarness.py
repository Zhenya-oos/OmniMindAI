"""Compile the production text transports against a deterministic, offline URLSession double."""
from pathlib import Path
import sys
target = Path(sys.argv[1])
root = Path("OmniMindAI/Services")
google = (root/"GeminiService.swift").read_text()
google = google[google.index("struct GeminiToolFileRequest"):google.index("    func fetchAvailableModels")] + google[google.index("    func generateChatResponseWithTools"):google.index("    func generateImage(")] + "}\n"
router = (root/"KeychainService.swift").read_text()
router = "@MainActor final class OpenRouterService {\n" + router[router.index("    func generateChatResponse("):]
anymodel = (root/"AnyModelService.swift").read_text()
anymodel = anymodel[anymodel.index("final class AnyModelService"):anymodel.index("    func image(")] + "}\n"
source = google + router + anymodel
source = source.replace("URLSession.shared","FixtureHTTP.shared")
assert "URLSession." not in source
target.write_text("""import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
enum ExportFileFormat: String { case docx; var shortBadge:String { rawValue } }
enum DocumentInput { static func problem(_ hint:String) -> Error { URLError(.badURL) } }
struct ChatAttachment {
    var id = UUID(), mimeType = "", fileName = "", isImage = false, isPDF = false
    var textContent: String?, base64Data: String?
}
struct ChatMessage {
    enum Role { case system,user,assistant }
    let content:String
    var id = UUID(), role = Role.user
    var attachments:[ChatAttachment]? = nil
}
""" + source)
