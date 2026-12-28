import Foundation

/// Purpose filtering also applies to persisted catalogs from older releases.
enum ModelCatalogPolicy {
    static func isChat(_ id: String) -> Bool {
        if id.hasPrefix("anymodel:") { return AnyModelRegistry.shared.route(id)?.isChat == true }
        let value = id.lowercased()
        guard !value.isEmpty else { return false }
        if ["am/free", "openrouter/free"].contains(value) { return true }
        let slug = value.split(separator: "/").last.map(String.init) ?? value
        let excluded = ["imagen", "veo-", "video", "image", "flux", "fibo", "kling", "transcrib", "translat", "embedding", "embed-", "rerank", "tts", "speech", "native-audio", "audio-preview", "live-", "-live", "robotics", "aqa", "moderation", "whisper", "text-to-speech", "text-to-image", "text-to-video", "computer-use"]
        return !excluded.contains(where: { slug.contains($0) })
    }
    static func isImage(_ id: String) -> Bool {
        if id.hasPrefix("anymodel:") { return AnyModelRegistry.shared.route(id)?.kind == "image" }
        let slug = id.lowercased().split(separator: "/").last.map(String.init) ?? id.lowercased()
        return !slug.contains("video") && !slug.contains("veo-") && !slug.contains("kling") && (slug.contains("imagen") || slug.contains("image") || slug.contains("flux") || slug.contains("fibo"))
    }
    static func routerChat(_ item: [String: Any]) -> Bool {
        guard let id = item["id"] as? String, isChat(id),
              let architecture = item["architecture"] as? [String: Any],
              let output = architecture["output_modalities"] as? [String], output.contains("text"),
              let input = architecture["input_modalities"] as? [String], input.contains("text") else { return false }
        if let endpoints = item["endpoints"] as? [String], !endpoints.contains("/api/v1/chat/completions") { return false }
        if id.hasSuffix(":free") || id == "openrouter/free" { return routerFree(item) }
        return true
    }
    static func routerFree(_ item: [String: Any]) -> Bool {
        guard let pricing = item["pricing"] as? [String: Any], pricing["prompt"] != nil, pricing["completion"] != nil else { return false }
        return pricing.values.allSatisfy { Double(String(describing: $0)) == 0 }
    }
    static func googleChat(_ id: String, methods: [String]) -> Bool {
        let lower = id.lowercased()
        return methods.contains("generateContent") && (lower.hasPrefix("gemini-") || lower.hasPrefix("gemma-")) && isChat(id)
    }
    // Route identity is not the display name. Different providers/tariffs stay distinct.
    static func routerIDs(_ rows: [[String: Any]]) -> [String] {
        let ids = Set(rows.filter(routerChat).compactMap { $0["id"] as? String })
        return ids.sorted { a, b in
            let af = a.hasSuffix(":free") || a == "openrouter/free"
            let bf = b.hasSuffix(":free") || b == "openrouter/free"
            return af == bf ? a < b : af
        }
    }
    static func vendorKey(_ provider: String) -> String {
        let key = provider.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "~ "))
        switch key {
        case "zhipu", "z.ai", "z-ai": return "z-ai"
        case "meta", "meta-llama": return "meta-llama"
        case "mistral", "mistralai": return "mistralai"
        case "xai", "x-ai": return "x-ai"
        case "moonshotai", "moonshot ai", "moonshot-ai", "moonshot": return "moonshot-ai"
        case "rekaai", "reka ai", "reka-ai", "reka": return "reka-ai"
        case "bytedance", "bytedance seed", "bytedance-seed": return "bytedance"
        case "cognitivecomputations", "cognitive-computations", "cognitive computations": return "cognitive-computations"
        case "ibm granite", "ibm-granite", "ibmgranite": return "ibm-granite"
        case "minimax", "mini-max": return "minimax"
        default: return key
        }
    }
    static func contextText(_ content: String) -> String? {
        // Errors remain in UI, but are not an assistant's conversational turn.
        if content.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("⚠️") { return nil }
        return content.components(separatedBy: "\n\n⚠️").first
    }
}


/// One linear pass per catalog/configuration change, never per model in a view.
/// Preserve the existing route precedence and payment policy.
struct ChatCatalogSnapshot {
    let loaded: [String]
    let council: [String]
    let chat: [String]
    let routerIDs: Set<String>
    let councilIDs: Set<String>
    let chatIDs: Set<String>

    init(text: [String], router: [String], activeAny: [String], hasGoogle: Bool,
         hasAny: Bool, hasRouter: Bool, allowPaidRouter: Bool, eligibleAny: Set<String>? = nil, includeAnyInCouncil: Bool = false, allowVariableRouter: Bool = true, includeGoogleInCouncil: Bool = false) {
        let routerSet = Set(router)
        let anySet = Set(activeAny)
        let all = MediaGenerationPolicy.merged(text, with: router).filter(ModelCatalogPolicy.isChat)
        let council = all.filter { (hasRouter && routerSet.contains($0) && (allowVariableRouter || !RouterPricingRegistry.shared.requiresConsent($0))) || (includeAnyInCouncil && hasAny && (eligibleAny ?? anySet).contains($0)) || (includeGoogleInCouncil && hasGoogle && !$0.contains("/") && ModelCatalogPolicy.googleChat($0, methods: ["generateContent"])) }
        let eligible = all.filter { id in
            if routerSet.contains(id) {
                return hasRouter && (AnyModelCatalog.isFreeRouter(id) || allowPaidRouter) && (allowVariableRouter || !RouterPricingRegistry.shared.requiresConsent(id))
            }
            if AnyModelCatalog.isRoute(id) { return hasAny && (eligibleAny ?? anySet).contains(id) }
            return hasGoogle && !id.contains("/") && ModelCatalogPolicy.googleChat(id, methods: ["generateContent"])
        }
        self.loaded = all
        self.council = council
        self.chat = eligible
        self.routerIDs = routerSet
        self.councilIDs = Set(council)
        self.chatIDs = Set(eligible)
    }
}

/// Accessed on the owning view model's MainActor. Invalidation is cheap;
/// consecutive updates coalesce until a consumer actually reads the catalog.
final class ChatCatalogCache {
    private var snapshot: ChatCatalogSnapshot?
    func invalidate() { snapshot = nil }
    func resolve(_ build: () -> ChatCatalogSnapshot) -> ChatCatalogSnapshot {
        if let snapshot { return snapshot }
        let next = build()
        snapshot = next
        return next
    }
}
