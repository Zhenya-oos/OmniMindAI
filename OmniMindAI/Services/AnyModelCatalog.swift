import Foundation

/// Explicit allowlist; no silent routing to paid or unrelated providers.
enum AnyModelCatalog {
    static let sol = "cx/gpt-6.2-sol"
    static let flux = "am/flux.2-klein-4b"
    static let nano = "am/nemotron-3-nano-omni-30b-a3b-reasoning"
    static let ultra = "am/nemotron-3-ultra-550b-a55b"
    // Candidate routes for vision; actual upstream support is checked by the API response.
    static let visionCandidates: Set<String> = [sol, nano, "am/free"]
    static let text = [ultra, "am/free", "am/laguna-xs-2.1", nano, "am/nemotron-3.5-lightning-30b-a3b", "am/riva-translate-4b-instruct-v2", sol]
    static func title(_ id: String) -> String? {
        switch id {
        case text[0]: return "Nemotron 3 Ultra"
        case text[1]: return "Free Auto Router"
        case text[2]: return "Laguna XS 2.1"
        case nano: return "Nemotron 3 Nano Omni"
        case text[4]: return "Nemotron 3.5 Lightning"
        case text[5]: return "Riva Translate v2"
        case sol: return "GPT-6.2 Sol"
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

