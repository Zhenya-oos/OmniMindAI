import Foundation

@main struct Update32Tests {
    static func main() {
        let original = "Сравни iPhone 16 Pro Max и iPhone 17 Pro Max"
        precondition(SearchQueryPolicy.contextual("Давай прямо здесь, в чате", previous: [original]) == original)
        precondition(SearchQueryPolicy.contextual("Что такое чёрная дыра?", previous: [original]) == "Что такое чёрная дыра?")
        precondition(SearchQueryPolicy.relevance(query: original, title: "Apple iPhone 17 Pro Max", url: "https://apple.com/iphone", snippet: "iPhone 16 Pro Max") > SearchQueryPolicy.relevance(query: original, title: "ChatGPT chats", url: "https://example.com", snippet: "Telegram folders"))
        precondition(GGUFFilePolicy.component("Qwen4-35B-A3B-P3-LoRA-r2-F16.gguf", size: 69_000_000) != nil)
        precondition(GGUFFilePolicy.component("mmproj-F16.gguf") != nil)
        precondition(GGUFFilePolicy.component("model-00001-of-00002.gguf") != nil)
        precondition(GGUFFilePolicy.component("Gemma-3-4B-IT-Q4_K_M.gguf", size: 2_490_000_000) == nil)
        precondition(GGUFFilePolicy.quant("model-UD-Q3_K_XL.gguf") == "UD-Q3_K_XL")
        precondition(StreamPayload.data(from: ": keep-alive") == nil)
        precondition(StreamPayload.data(from: "data: [DONE]") == "[DONE]")
        let gem: [String: Any] = ["candidates": [["content": ["parts": [["text": "hidden", "thought": true], ["text": "hello"], ["text": " world"]]]]]]
        precondition(StreamPayload.geminiText(gem) == "hello world")
        precondition(StreamPayload.routerText(["choices": [["delta": ["content": "ok"]]]]) == "ok")
        precondition(StreamPayload.routerText(["choices": []]) == "")
        precondition(AssistantContext.instruction(model: "test-model", mode: "local").contains("OmniMind AI"))
        print("Update 3.2: 13 checks passed")
    }
}
