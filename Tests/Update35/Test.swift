import Foundation
@main struct Update35Tests {
    static func main() {
        let rows: [[String: Any]] = [["role":"user", "content":[AnyModelRequestPolicy.textPart("Describe"), AnyModelRequestPolicy.imagePart(mime: "image/jpeg", base64: "AAE=")]]]
        let body = AnyModelRequestPolicy.chatBody(model: AnyModelCatalog.nano, rows: rows, streaming: true)
        precondition(body["stream"] as? Bool == true)
        let decoded = try! JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: body)) as! [String: Any]
        let parts = (decoded["messages"] as! [[String: Any]])[0]["content"] as! [[String: Any]]
        precondition(parts.count == 2)
        precondition(parts[1]["type"] as? String == "image_url")
        precondition((parts[1]["image_url"] as? [String: String])?["url"] == "data:image/jpeg;base64,AAE=")
        precondition(AnyModelRequestPolicy.chatBody(model: AnyModelCatalog.ultra, rows: rows, streaming: false)["stream"] == nil)
        precondition(AnyModelCatalog.visionCandidates.contains(AnyModelCatalog.sol))
        precondition(!AnyModelCatalog.visionCandidates.contains(AnyModelCatalog.ultra))
        let diagnostic = AnyModelRequestPolicy.errorDetail(Data(#"{"error":{"message":"Invalid model, Bearer secret123, key=example-key"}}"#.utf8), key: "example-key")!
        precondition(diagnostic.contains("Invalid model") && !diagnostic.contains("secret123") && !diagnostic.contains("example-key"))
        precondition(AnyModelRequestPolicy.errorDetail(Data("not JSON".utf8), key: "secret") == nil)
        precondition(ChatMediaCommand.imagePrompt(" /image космос ") == "космос")
        precondition(ChatMediaCommand.imagePrompt("Что такое /image космос") == nil)
        precondition(ChatMediaCommand.imagePrompt("/image ") == nil)
        let linked = CitationMarkup.link("Факт [1][2], `code[1]` [3]", sources: [(1,"https://example.com/a"),(2,"https://example.com/b"),(3,"file:///tmp/x")])
        precondition(linked == "Факт [1](https://example.com/a) [2](https://example.com/b), `code[1]` [3]", linked)
        precondition(CitationMarkup.link("[1](https://old.example)", sources: [(1,"https://new.example")]) == "[1](https://old.example)")
        precondition(AssistantContext.instruction(model: "test", mode: "cloud").contains("Не приветствуй заново"))
        let setup = GoogleLiveProtocol.setup(engine: .gemini4, targetLanguage: "ru", allowInterruption: true)["setup"] as! [String: Any]
        precondition((setup["realtimeInputConfig"] as? [String: Any])?["activityHandling"] as? String == "START_OF_ACTIVITY_INTERRUPTS")
        precondition(TavilySearchDepth.allCases.map(\.queryLimit) == [1,3,5,10])
        precondition(TavilySearchDepth.allCases.map(\.sourceLimit) == [5,10,20,40])
        precondition(TavilySearchDepth.allCases.map(\.maxCredits) == [2,6,10,20])
        precondition(TavilySearchDepth.allCases.map(\.apiDepth) == ["basic","advanced","advanced","advanced"])
        precondition(SearchPlanningPolicy.queries(from: #"```json ["Avengers Doomsday ending explained", "Avengers Doomsday ending explained", "x", "cast interviews"] ```"#, limit: 3) == ["Avengers Doomsday ending explained", "cast interviews"])
        precondition(SearchPlanningPolicy.queries(from: "not JSON", limit: 5).isEmpty)
        precondition(SearchPlanningPolicy.queries(from: #"["one topic", "second topic"]"#, limit: 1) == ["one topic"])
        print("Update 3.5: 23 checks passed")
    }
}
