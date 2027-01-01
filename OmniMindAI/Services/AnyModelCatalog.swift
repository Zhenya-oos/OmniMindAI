import Foundation

/// Explicit allowlist; no silent routing to paid or unrelated providers.
enum AnyModelCatalog {
    static let sol = "cx/gpt-6.2-sol"
    static let claude = "cc/claude-haiku-5-5"
    static let flux = "am/flux.2-klein-4b"
    static let nano = "am/nemotron-3-nano-omni-30b-a3b-reasoning"
    static let ultra = "am/nemotron-3-ultra-550b-a55b"
    static let text = [ "am/free", "am/laguna-xs-2.1", nano, "am/nemotron-3.5-lightning-30b-a3b", sol, claude]
    static let paid: Set<String> = [sol, claude]
    static func isRoute(_ id: String) -> Bool { id.hasPrefix("anymodel:") || text.contains(id) || ["am/", "cx/", "cc/"].contains(where: { id.hasPrefix($0) }) }
    static func isFreeRouter(_ id: String) -> Bool { RouterPricingRegistry.shared.free(id) ?? (id == "openrouter/free" || (id.contains("/") && id.hasSuffix(":free"))) }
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
        if id.hasPrefix("anymodel:") { return AnyModelRegistry.shared.route(id)?.vendor ?? "Другие модели" }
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
        if id.hasPrefix("anymodel:") { return AnyModelRegistry.shared.route(id)?.title ?? String(rawID(id).split(separator: "/").last ?? "") }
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



extension AnyModelCatalog {
    static func rawID(_ id: String) -> String { id.hasPrefix("anymodel:") ? String(id.dropFirst(9)) : id }
    static func isTextRoute(_ id: String) -> Bool {
        if let route = AnyModelRegistry.shared.route(id) { return route.isChat }
        return text.contains(id)
    }
    static func isImageRoute(_ id: String) -> Bool {
        if let route = AnyModelRegistry.shared.route(id) { return route.kind == "image" }
        return MediaGenerationPolicy.images.contains(id)
    }
    static func isConfirmedFree(_ id: String) -> Bool { AnyModelRegistry.shared.route(id)?.free == true }
    static func isVision(_ id: String) -> Bool { visionSupport(id) == true }
    static func visionSupport(_ id: String) -> Bool? {
        if let route = AnyModelRegistry.shared.route(id) {
            if let modalities = route.modalities { return modalities.contains("image") }
            if route.kind == "imageToText" { return true }
        }
        return nil
    }
}

/// The wire catalog's `kind` is absent for ordinary chat; `imageToText` also uses chat.
/// New routes are namespaced locally so identical IDs from two gateways never collide.
struct AnyModelRoute: Codable, Equatable {
    let raw: String
    let kind: String?
    let unit: String?
    let input: Double?
    let output: Double?
    let base: Double?
    var modalities: [String]? = nil
    var displayName: String? = nil
    var scales: [String: [String: Double]]? = nil
    var supportsTools: Bool? = nil
    var contextLength: Int? = nil
    var id: String { (AnyModelCatalog.text.contains(raw) || MediaGenerationPolicy.images.contains(raw)) ? raw : "anymodel:" + raw }
    var isChat: Bool { kind == nil || kind == "imageToText" }
    var knownPrice: Bool {
        guard let input, let output, input.isFinite, output.isFinite, input >= 0, output >= 0 else { return false }
        if isChat { return unit == "token" }
        return unit == "image" && base.map { $0.isFinite && $0 >= 0 } == true
    }
    var free: Bool { knownPrice && input == 0 && output == 0 && (isChat || (kind == "image" && base == 0)) }
    var title: String {
        let name = displayName ?? raw.split(separator: "/").last.map { String($0).replacingOccurrences(of: "-", with: " ") } ?? raw
        return name.split(separator: " ").map { word in
            let lower = word.lowercased()
            if ["gpt", "glm", "ernie", "vl", "ai", "flux"].contains(lower) { return lower.uppercased() }
            return word.prefix(1).uppercased() + word.dropFirst()
        }.joined(separator: " ")
    }
    var vendor: String {
        let slug = (raw.split(separator: "/").last.map(String.init) ?? title).lowercased().replacingOccurrences(of: "-", with: " ")
        for (prefix, name) in [("gpt", "OpenAI"), ("o1", "OpenAI"), ("o3", "OpenAI"), ("claude", "Anthropic"), ("gemini", "Google"), ("gemma", "Google"), ("imagen", "Google"), ("nemotron", "NVIDIA"), ("deepseek", "DeepSeek"), ("qwen", "Qwen"), ("ernie", "Baidu"), ("glm", "Zhipu"), ("kimi", "Moonshot AI"), ("grok", "xAI"), ("llama", "Meta"), ("mistral", "Mistral AI"), ("flux", "Black Forest Labs"), ("fibo", "Bria"), ("seedream", "ByteDance"), ("seedance", "ByteDance"), ("nano banana", "Google"), ("reka", "Reka AI")] where slug.hasPrefix(prefix) { return name }
        return "Другие модели"
    }
    static func decode(_ data: Data) throws -> [Self] {
        struct Wire: Decodable {
            struct Row: Decodable {
                struct Billing: Decodable {
                    struct Coefficient: Decodable { let input: Double?; let output: Double? }
                    let unit: String?; let coefficient: Coefficient?; let base_tokens: Double?; let scales: [String: [String: Double]]?
                    enum CodingKeys: String, CodingKey { case unit, coefficient, base_tokens, scales }
                    init(from decoder: Decoder) throws {
                        let c = try decoder.container(keyedBy: CodingKeys.self)
                        unit = try? c.decodeIfPresent(String.self, forKey: .unit)
                        coefficient = try? c.decodeIfPresent(Coefficient.self, forKey: .coefficient)
                        base_tokens = try? c.decodeIfPresent(Double.self, forKey: .base_tokens)
                        scales = try? c.decodeIfPresent([String: [String: Double]].self, forKey: .scales)
                    }
                }
                struct Modalities: Decodable {
                    let input_modalities: [String]?
                    let tools: Bool?
                    let function_calling: Bool?
                    enum CodingKeys: String, CodingKey { case input_modalities, tools, function_calling }
                    init(from decoder: Decoder) throws {
                        let c = try decoder.container(keyedBy: CodingKeys.self)
                        input_modalities = try? c.decode([String].self, forKey:.input_modalities)
                        tools = try? c.decode(Bool.self, forKey:.tools)
                        function_calling = try? c.decode(Bool.self, forKey:.function_calling)
                    }
                }
                let id: String; let kind: String?; let billing: Billing?; let name: String?
                let capabilities: Modalities?; let architecture: Modalities?
                let supported: [String]?
                let window: Int?
                enum CodingKeys: String, CodingKey { case id, kind, billing, name, capabilities, architecture, supported_parameters, context_length, context_window, max_context_length }
                init(from decoder: Decoder) throws {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    id = try c.decode(String.self, forKey: .id)
                    window = [.context_length,.context_window,.max_context_length].compactMap { (key:CodingKeys) -> Int? in
                        if let n = try? c.decode(Int.self,forKey:key) { return n }
                        return (try? c.decode(String.self,forKey:key)).flatMap(Int.init)
                    }.first
                    supported = try? c.decodeIfPresent([String].self, forKey:.supported_parameters)
                    kind = try c.decodeIfPresent(String.self, forKey: .kind)
                    billing = try? c.decodeIfPresent(Billing.self, forKey: .billing)
                    name = try? c.decodeIfPresent(String.self, forKey: .name)
                    capabilities = try? c.decodeIfPresent(Modalities.self, forKey: .capabilities)
                    architecture = try? c.decodeIfPresent(Modalities.self, forKey: .architecture)
                }
            }
            let data: [Row]
        }
        let rows = try JSONDecoder().decode(Wire.self, from: data).data
        var seen = Set<String>()
        let result = rows.compactMap { row -> Self? in
            guard row.id.range(of: #"^[a-zA-Z0-9._:/-]{1,200}$"#, options: .regularExpression) != nil,
                  row.id.contains("/"), !row.id.hasPrefix("anymodel:"), seen.insert(row.id).inserted else { return nil }
            return Self(raw: row.id, kind: row.kind, unit: row.billing?.unit, input: row.billing?.coefficient?.input, output: row.billing?.coefficient?.output, base: row.billing?.base_tokens, modalities: row.capabilities?.input_modalities ?? row.architecture?.input_modalities, displayName: row.name, scales: row.billing?.scales, supportsTools: row.capabilities?.tools ?? row.capabilities?.function_calling ?? row.supported?.contains("tools"), contextLength:row.window)
        }
        guard !result.isEmpty else { throw NSError(domain: "AnyModelCatalog", code: 502, userInfo: [NSLocalizedDescriptionKey: "Пустой каталог AnyModel"]) }
        return result
    }
}
final class AnyModelRegistry {
    static let shared = AnyModelRegistry()
    private let lock = NSLock()
    private var routes: [String: AnyModelRoute] = [:]
    func replace(_ values: [AnyModelRoute]) { lock.lock(); defer { lock.unlock() }; routes = Dictionary(values.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
    func route(_ id: String) -> AnyModelRoute? { lock.lock(); defer { lock.unlock() }; return routes[id] }
}


final class RouterPricingRegistry {
    static let shared = RouterPricingRegistry()
    private let lock = NSLock()
    private var prices: [String: Bool] = [:]
    private var tokenPrices: [String: [Double]] = [:]
    private var inputModalities: [String: [String]] = [:]
    private var confirmed = false
    private var variableIDs = Set<String>()
    private var toolIDs = Set<String>()
    private var contextWindows = [String:Int]()
    func window(_ id:String) -> Int? { lock.lock(); defer { lock.unlock() }; return contextWindows[id] }
    func supportsTools(_ id: String) -> Bool { lock.lock(); defer { lock.unlock() }; return toolIDs.contains(id) }
    static func isFree(_ item: [String: Any]) -> Bool {
        guard let pricing = item["pricing"] as? [String: Any], pricing["prompt"] != nil, pricing["completion"] != nil else { return false }
        return pricing.values.allSatisfy { Double(String(describing: $0)) == 0 }
    }
    func replace(_ rows: [[String: Any]]) {
        let values = rows.compactMap { row -> (String, Bool)? in
            guard let id = row["id"] as? String else { return nil }
            return (id, Self.isFree(row))
        }
        lock.lock(); defer { lock.unlock() }
        contextWindows = [:]
        for row in rows {
            if let id = row["id"] as? String, let n = row["context_length"] as? Int, n > 0 { contextWindows[id] = n }
        }
        prices = Dictionary(values, uniquingKeysWith: { $0 && $1 }); confirmed = true
        tokenPrices = Dictionary(rows.compactMap { row -> (String, [Double])? in
            guard let id = row["id"] as? String, let p = row["pricing"] as? [String: Any],
                  let input = p["prompt"].flatMap({ Double(String(describing: $0)) }), let output = p["completion"].flatMap({ Double(String(describing: $0)) }), input.isFinite, output.isFinite, input >= 0, output >= 0 else { return nil }
            return (id, [input, output])
        }, uniquingKeysWith: { first, _ in first })
        inputModalities = Dictionary(rows.compactMap { row -> (String, [String])? in
            guard let id = row["id"] as? String, let a = row["architecture"] as? [String: Any], let inputs = a["input_modalities"] as? [String] else { return nil }
            return (id, inputs)
        }, uniquingKeysWith: { first, _ in first })
        toolIDs = Set(rows.compactMap { row -> String? in
            guard (row["supported_parameters"] as? [String])?.contains("tools") == true else { return nil }
            return row["id"] as? String
        })
        variableIDs = Set(rows.compactMap { row -> String? in
            guard let id = row["id"] as? String else { return nil }
            guard let p = row["pricing"] as? [String: Any], p["prompt"] != nil, p["completion"] != nil, p.values.allSatisfy({ (Double(String(describing: $0)).map { $0.isFinite && $0 >= 0 }) == true }) else { return id }; return nil
        })
    }
    func rates(_ id: String) -> [Double]? { lock.lock(); defer { lock.unlock() }; return tokenPrices[id] }
    func vision(_ id: String) -> Bool? { lock.lock(); defer { lock.unlock() }; return inputModalities[id].map { $0.contains("image") } }
    func requiresConsent(_ id: String) -> Bool { lock.lock(); defer { lock.unlock() }; return id == "openrouter/auto" || variableIDs.contains(id) }
    func free(_ id: String) -> Bool? { lock.lock(); defer { lock.unlock() }; return confirmed ? (prices[id] ?? false) : nil }
}
