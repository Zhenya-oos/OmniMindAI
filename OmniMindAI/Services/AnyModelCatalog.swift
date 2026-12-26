import Foundation

/// Explicit allowlist; no silent routing to paid or unrelated providers.
enum AnyModelCatalog {
    static let sol = "cx/gpt-6.2-sol"
    static let claude = "cc/claude-haiku-5-5"
    static let flux = "am/flux.2-klein-4b"
    static let nano = "am/nemotron-3-nano-omni-30b-a3b-reasoning"
    static let ultra = "am/nemotron-3-ultra-550b-a55b"
    // Candidate routes for vision; actual upstream support is checked by the API response.
    static let visionCandidates: Set<String> = [sol, nano, "am/free"]
    static let text = [ "am/free", "am/laguna-xs-2.1", nano, "am/nemotron-3.5-lightning-30b-a3b", "am/riva-translate-4b-instruct-v2", sol, claude]
    static let paid: Set<String> = [sol, claude]
    static func isRoute(_ id: String) -> Bool { ["am/", "cx/", "cc/"].contains(where: { id.hasPrefix($0) }) }
    static func isFreeRouter(_ id: String) -> Bool { id == "openrouter/free" || (id.contains("/") && id.hasSuffix(":free")) }
    static func activeText(_ ids: [String]) -> [String] { text.filter { ids.contains($0) } }
    static func decodeTextCatalog(_ data: Data) throws -> [String] {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["data"] as? [[String: Any]], !rows.isEmpty,
              rows.allSatisfy({ ($0["id"] as? String)?.isEmpty == false }) else {
            throw NSError(domain: "AnyModelCatalog", code: 502, userInfo: [NSLocalizedDescriptionKey: "Каталог моделей не подтверждён."])
        }
        return activeText(rows.compactMap { $0["id"] as? String })
    }
    static func vendor(_ id: String) -> String {
        switch id {
        case sol, MediaGenerationPolicy.gptImage: return "OpenAI"
        case claude: return "Anthropic"
        case ultra, nano, "am/nemotron-3.5-lightning-30b-a3b", "am/riva-translate-4b-instruct-v2": return "NVIDIA"
        case "am/free": return "Авто-выбор"
        case flux: return "Black Forest Labs"
        case MediaGenerationPolicy.grok: return "xAI"
        default: return "Другие модели"
        }
    }
    static func title(_ id: String) -> String? {
        switch id {
        case ultra: return "Nemotron 3 Ultra"
        case "am/free": return "Free Auto Router"
        case "am/laguna-xs-2.1": return "Laguna XS 2.1"
        case nano: return "Nemotron 3 Nano Omni"
        case "am/nemotron-3.5-lightning-30b-a3b": return "Nemotron 3.5 Lightning"
        case "am/riva-translate-4b-instruct-v2": return "Riva Translate v2"
        case sol: return "GPT-6.2 Sol"
        case claude: return "Claude Haiku 5.5"
        case flux: return "FLUX.2 Klein 4B"
        case MediaGenerationPolicy.fibo: return "Fibo 2"
        case MediaGenerationPolicy.fiboLite: return "Fibo Lite"
        case MediaGenerationPolicy.gptImage: return "GPT Image 2.5"
        case MediaGenerationPolicy.grok: return "Grok Imagine Video 1.5"
        case MediaGenerationPolicy.kling: return "Kling 3.0"
        default: return nil
        }
    }
}

