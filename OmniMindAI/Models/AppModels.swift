import Foundation
import SwiftUI

enum AIMode: String, CaseIterable, Identifiable {
    case local = "Локальный ИИ"
    case cloud = "Gemini Cloud"
    case council = "Консилиум ИИ"
    
    var id: String { rawValue }
    
    var icon: String {
        switch self {
        case .local: return "cpu"
        case .cloud: return "sparkles"
        case .council: return "person.3.sequence.fill"
        }
    }
}

struct SearchSource: Identifiable, Codable, Hashable {
    let id: UUID
    let title: String
    let url: String
    let snippet: String
    
    enum CodingKeys: String, CodingKey {
        case id
        case title
        case url
        case snippet = "content"
    }
    
    init(id: UUID = UUID(), title: String, url: String, snippet: String) {
        self.id = id
        self.title = title
        self.url = url
        self.snippet = snippet
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        self.title = try container.decode(String.self, forKey: .title)
        self.url = try container.decode(String.self, forKey: .url)
        self.snippet = try container.decode(String.self, forKey: .snippet)
    }
}

enum MessageRole: String, Codable {
    case user
    case assistant
    case system
}

struct ChatAttachment: Identifiable, Codable, Hashable {
    var id = UUID()
    let fileName: String
    let mimeType: String
    let base64Data: String?
    let textContent: String?
    
    var isImage: Bool {
        mimeType.lowercased().hasPrefix("image/")
    }
    
    var isPDF: Bool {
        mimeType.lowercased() == "application/pdf"
    }
}

// MARK: - Промежуточные ответы агентов Консилиума (скрыты под спойлером)
struct ConsiliumAgentThought: Identifiable, Codable, Hashable {
    var id = UUID()
    let roleTitle: String     // Например: "🏛 Архитектор" или "🔍 Критик"
    let modelId: String       // Технический ID модели для отображения красивого бейджа
    let content: String       // Текст черновика или анализа
}

struct ChatMessage: Identifiable, Codable, Hashable {
    var id = UUID()
    let role: MessageRole
    var content: String
    let timestamp: Date
    var agentName: String?
    var sources: [SearchSource]?
    var attachments: [ChatAttachment]?
    var consiliumThoughts: [ConsiliumAgentThought]?
    
    init(
        id: UUID = UUID(),
        role: MessageRole,
        content: String,
        timestamp: Date = Date(),
        agentName: String? = nil,
        sources: [SearchSource]? = nil,
        attachments: [ChatAttachment]? = nil,
        consiliumThoughts: [ConsiliumAgentThought]? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
        self.agentName = agentName
        self.sources = sources
        self.attachments = attachments
        self.consiliumThoughts = consiliumThoughts
    }
}

struct ChatSession: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var updatedAt: Date
    var messages: [ChatMessage]
    
    init(
        id: UUID = UUID(),
        title: String = "Новый диалог",
        updatedAt: Date = Date(),
        messages: [ChatMessage] = []
    ) {
        self.id = id
        self.title = title
        self.updatedAt = updatedAt
        self.messages = messages
    }
}

struct LocalModelPreset: Identifiable, Hashable {
    var id: String { fileName }
    let name: String
    let fileName: String
    let sizeLabel: String
    let description: String
    let downloadURL: String
    
    static let presets: [LocalModelPreset] = [
        LocalModelPreset(
            name: "Qwen 2.5 3B Instruct (Q4_K_M)",
            fileName: "qwen2.5-3b-instruct-q4_k_m.gguf",
            sizeLabel: "~2.1 ГБ",
            description: "Оптимальный баланс скорости и логики для A18 Pro",
            downloadURL: "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf?download=true"
        ),
        LocalModelPreset(
            name: "Llama 3.2 3B Instruct (Q4_K_M)",
            fileName: "Llama-3.2-3B-Instruct-Q4_K_M.gguf",
            sizeLabel: "~2.0 ГБ",
            description: "Быстрая компактная модель от Meta",
            downloadURL: "https://huggingface.co/bartowski/Llama-3.2-3B-Instruct-GGUF/resolve/main/Llama-3.2-3B-Instruct-Q4_K_M.gguf?download=true"
        ),
        LocalModelPreset(
            name: "Qwen 2.5 1.5B Instruct (Q4_K_M)",
            fileName: "qwen2.5-1.5b-instruct-q4_k_m.gguf",
            sizeLabel: "~1.1 ГБ",
            description: "Сверхбыстрая лёгкая модель для мгновенных ответов",
            downloadURL: "https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf?download=true"
        )
    ]
}

// MARK: - Человеческие названия моделей и фирменные значки вендоров
struct ModelBrandInfo: Hashable {
    let vendorName: String      // Например: "NVIDIA", "Google", "Meta"
    let shortModelName: String  // Например: "Nemotron 3 Nano 30B", "Gemini 3.5 Flash"
    let iconSystemName: String  // Векторный символ SF Symbols
    let brandColor: Color       // Фирменный оттенок компании
    let isFreeTier: Bool        // Бесплатная модель (:free)
    
    var fullDisplayName: String {
        if vendorName.isEmpty || shortModelName.lowercased().hasPrefix(vendorName.lowercased()) {
            return shortModelName
        }
        return "\(vendorName) \(shortModelName)"
    }
}

enum ModelBrandFormatter {
    static func format(_ rawIdentifier: String) -> ModelBrandInfo {
        let trimmed = rawIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ModelBrandInfo(
                vendorName: "OmniMind",
                shortModelName: "ИИ-ассистент",
                iconSystemName: "sparkles",
                brandColor: .blue,
                isFreeTier: false
            )
        }
        
        let lowerTrimmed = trimmed.lowercased()
        let isFree = lowerTrimmed.hasSuffix(":free") || lowerTrimmed == "openrouter/free"
        
        if lowerTrimmed == "openrouter/free" {
            return ModelBrandInfo(
                vendorName: "OpenRouter",
                shortModelName: "Авто-выбор",
                iconSystemName: "wand.and.stars",
                brandColor: .mint,
                isFreeTier: true
            )
        }
        
        var working = trimmed
        let isLocalGGUF = lowerTrimmed.hasSuffix(".gguf")
        if let ggufRange = working.range(of: ".gguf", options: .caseInsensitive) {
            working = String(working[..<ggufRange.lowerBound])
        }
        
        let parts = working.split(separator: "/", maxSplits: 1).map(String.init)
        let hasCloudPrefix = parts.count == 2
        let providerRaw = hasCloudPrefix ? parts[0].lowercased() : detectVendorFromSlug(working.lowercased(), isLocal: isLocalGGUF)
        var modelSlug = hasCloudPrefix ? parts[1] : working
        
        if let colonIdx = modelSlug.firstIndex(of: ":") {
            modelSlug = String(modelSlug[..<colonIdx])
        }
        
        // Разбиваем на токены и отфильтровываем только чистый технический шум (длинные суффиксы перед короткими)
        let ignoredTokens: Set<String> = [
            "instruct", "it", "chat", "gguf", "fp8", "bf16",
            "q4_k_m", "q4_k_s", "q5_k_m", "q8_0", "q4_0", "q3_k_m", "iq4_xs",
            "a3b", "a22b"
        ]
        
        let rawTokens = modelSlug
            .replacingOccurrences(of: "_", with: "-")
            .split(separator: "-")
            .map(String.init)
            .filter { !$0.isEmpty }
        
        let formattedWords: [String] = rawTokens.compactMap { word in
            let lower = word.lowercased()
            if ignoredTokens.contains(lower) {
                return nil
            }
            // Размеры моделей (8b, 30b, 70b) сохраняем в красивом верхнем регистре (8B, 30B, 70B)
            if lower.range(of: #"^\d+(\.\d+)?b$"#, options: .regularExpression) != nil {
                return lower.uppercased()
            }
            switch lower {
            case "gpt": return "GPT"
            case "vl": return "VL"
            case "r1": return "R1"
            case "v3": return "V3"
            case "o1", "o3", "o4": return lower.uppercased()
            case "ai": return "AI"
            case "lfm": return "LFM"
            case "glm": return "GLM"
            case "exp", "experimental": return "Exp"
            case "preview": return "Preview"
            case "reasoning": return "(Reasoning)"
            case "qwen", "qwen2.5", "qwen3":
                return word.replacingOccurrences(of: "qwen", with: "Qwen", options: .caseInsensitive)
            default:
                if word.first?.isNumber == true {
                    return word
                }
                return word.prefix(1).uppercased() + word.dropFirst()
            }
        }
        
        let cleanModelName = formattedWords.isEmpty ? modelSlug : formattedWords.joined(separator: " ")
        let brand = vendorStyle(for: providerRaw, isCloudFallback: hasCloudPrefix)
        
        return ModelBrandInfo(
            vendorName: brand.name,
            shortModelName: cleanModelName,
            iconSystemName: brand.icon,
            brandColor: brand.color,
            isFreeTier: isFree
        )
    }
    
    private static func detectVendorFromSlug(_ lower: String, isLocal: Bool) -> String {
        if lower.contains("gemini") || lower.contains("gemma") { return "google" }
        if lower.contains("llama") { return "meta-llama" }
        if lower.contains("qwen") { return "qwen" }
        if lower.contains("nemotron") { return "nvidia" }
        if lower.contains("deepseek") { return "deepseek" }
        if lower.contains("claude") { return "anthropic" }
        if lower.contains("gpt") || lower.hasPrefix("o1") || lower.hasPrefix("o3") || lower.hasPrefix("o4") { return "openai" }
        if lower.contains("mistral") || lower.contains("mixtral") { return "mistralai" }
        if lower.contains("grok") { return "x-ai" }
        if lower.contains("lfm") { return "liquid" }
        if lower.contains("glm") { return "z-ai" }
        return isLocal ? "local" : "cloud-unknown"
    }
    
    private static func vendorStyle(for provider: String, isCloudFallback: Bool) -> (name: String, icon: String, color: Color) {
        switch provider {
        case "google":
            return ("Google", "sparkles", Color(red: 0.26, green: 0.52, blue: 0.96))
        case "nvidia":
            return ("NVIDIA", "cpu.fill", Color(red: 0.46, green: 0.73, blue: 0.0))
        case "meta", "meta-llama":
            return ("Meta", "infinity", Color(red: 0.04, green: 0.52, blue: 1.0))
        case "qwen", "alibaba":
            return ("Qwen", "waveform.path.ecg", Color(red: 0.45, green: 0.35, blue: 0.95))
        case "anthropic":
            return ("Anthropic", "sun.max.fill", Color(red: 0.85, green: 0.47, blue: 0.34))
        case "openai":
            return ("OpenAI", "aperture", Color(red: 0.06, green: 0.64, blue: 0.50))
        case "deepseek":
            return ("DeepSeek", "scope", Color(red: 0.15, green: 0.45, blue: 0.95))
        case "mistralai", "mistral":
            return ("Mistral", "wind", Color(red: 0.95, green: 0.45, blue: 0.15))
        case "x-ai", "xai":
            return ("xAI", "bolt.fill", Color.primary)
        case "liquid":
            return ("Liquid AI", "drop.fill", Color.cyan)
        case "z-ai", "zhipu":
            return ("Zhipu", "atom", Color.indigo)
        case "openrouter":
            return ("OpenRouter", "arrow.triangle.branch", Color.mint)
        case "local":
            return ("Локально", "iphone", Color.orange)
        default:
            if isCloudFallback {
                let prettyVendor = provider.prefix(1).uppercased() + provider.dropFirst()
                return (prettyVendor, "cloud.fill", Color.teal)
            }
            return ("Облако", "cloud.fill", Color.teal)
        }
    }
}

// MARK: - Переводчик технических ошибок API на понятный человеческий язык
enum APIErrorMapper {
    static func humanReadable(_ error: Error) -> String {
        let nsError = error as NSError
        
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorDataNotAllowed:
                return "Нет подключения к интернету. Проверьте Wi-Fi или мобильную сеть."
            case NSURLErrorTimedOut:
                return "Нейросеть отвечает слишком долго (таймаут). Попробуйте повторить запрос."
            case NSURLErrorCancelled:
                return "Запрос был отменён."
            default:
                return "Сбой сетевого соединения. Попробуйте ещё раз через пару секунд."
            }
        }
        
        let rawText = error.localizedDescription
        let httpCode = (nsError.domain == "HTTP" || (400...599).contains(nsError.code)) ? nsError.code : nil
        return humanReadable(rawMessage: rawText, statusCode: httpCode)
    }
    
    static func humanReadable(rawMessage: String, statusCode: Int? = nil) -> String {
        let lower = rawMessage.lowercased()
        
        let retrySeconds = extractRetrySeconds(from: rawMessage)
        let waitHint = retrySeconds.map { " Подождите \($0) сек. и попробуйте снова." } ?? " Подождите пару секунд и повторите запрос."
        
        // 1. Лимиты / перегрузка (429)
        if statusCode == 429 || lower.contains("\"code\":429") || lower.contains("rate-limited") || lower.contains("rate limit") || lower.contains("overloaded") || lower.contains("quota exceeded") || lower.contains("resource_exhausted") {
            return "Модель временно перегружена запросами.\(waitHint)"
        }
        
        // 2. Закончился баланс / кредиты (402)
        if statusCode == 402 || lower.contains("\"code\":402") || lower.contains("insufficient credits") || lower.contains("payment required") || lower.contains("more credits") {
            return "На балансе API закончились средства. Пополните счёт или выберите бесплатную модель (:free) в Настройках."
        }
        
        // 3. Ошибка авторизации / неверный ключ (401 / 403)
        if statusCode == 401 || statusCode == 403 || lower.contains("\"code\":401") || lower.contains("\"code\":403") || lower.contains("invalid api key") || lower.contains("unauthorized") || lower.contains("api_key_invalid") {
            return "Неверный API-ключ или нет доступа к этой модели. Проверьте ключ в разделе «Настройки»."
        }
        
        // 4. Модель недоступна / удалена (404)
        if statusCode == 404 || lower.contains("\"code\":404") || lower.contains("no endpoints found") || lower.contains("model not found") || lower.contains("is not found") {
            return "Выбранная модель сейчас недоступна у провайдера. Выберите другую модель или «Авто-выбор (Бесплатно)» в Настройках."
        }
        
        // 5. Слишком длинный запрос / контекст (413)
        if statusCode == 413 || lower.contains("context length") || lower.contains("maximum context") || lower.contains("too many tokens") {
            return "Запрос или прикреплённый файл слишком большой для этой модели. Сократите текст или начните новый диалог."
        }
        
        // 6. Временный сбой серверов (5xx)
        let isServerStatus = statusCode.map { (500...599).contains($0) } ?? false
        if isServerStatus || lower.contains("bad gateway") || lower.contains("service unavailable") || lower.contains("internal server error") {
            return "Временный сбой на стороне сервера нейросети. Повторите запрос через несколько секунд."
        }
        
        // 7. Если пришёл сырой JSON без распознанного кода — заменяем на спокойное сообщение
        if rawMessage.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
            return "Сервер нейросети временно отклонил запрос. Попробуйте повторить через пару секунд или сменить модель."
        }
        
        return rawMessage
    }
    
    static func extractRetrySeconds(from text: String) -> Int? {
        let patterns = [
            #""retry_after_seconds"\s*:\s*(\d+)"#,
            #""Retry-After"\s*:\s*"?(\d+)"?"#,
            #"retry in (\d+)\s*s"#
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               match.numberOfRanges > 1,
               let range = Range(match.range(at: 1), in: text),
               let seconds = Int(text[range]), seconds > 0 {
                return seconds
            }
        }
        return nil
    }
}
