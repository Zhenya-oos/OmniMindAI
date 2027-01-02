import Foundation
import SwiftUI

enum AIMode: String, CaseIterable, Identifiable {
    case local = "Локальный ИИ"
    case cloud = "Gemini Cloud"
    case council = "Консилиум ИИ"
    
    var id: String { rawValue }
    var displayName: String { self == .cloud ? "Облачный ИИ" : rawValue }
    
    var icon: String {
        switch self {
        case .local: return "cpu"
        case .cloud: return "sparkles"
        case .council: return "person.3.sequence.fill"
        }
    }
}

struct OpenRouterKeyInfo: Equatable {
    let label: String?
    let usage: Double
    let limit: Double?
    let limitRemaining: Double?
    let isFreeTier: Bool
    let checkedAt: Date
    
    var formattedUsage: String {
        String(format: "$%.4f", usage)
    }
    
    var formattedLimit: String {
        guard let limit else { return "Без лимита" }
        return String(format: "$%.2f", limit)
    }
    
    var formattedRemaining: String {
        if let rem = limitRemaining {
            return String(format: "$%.2f", rem)
        }
        if let limit {
            return String(format: "$%.2f", max(limit - usage, 0))
        }
        return isFreeTier ? "Бесплатный пул" : "Не ограничен"
    }
}

struct SearchSource: Identifiable, Codable, Hashable {
    let id: UUID
    let title: String
    let url: String
    let snippet: String
    let citationIndex: Int?
    let cited: Bool?
    let publishedDate: String?
    let searchScore: Double?
    
    enum CodingKeys: String, CodingKey {
        case id
        case title
        case url
        case snippet = "content"
        case citationIndex, cited
        case publishedDate = "published_date"
        case searchScore = "score"
    }
    
    init(id: UUID = UUID(), title: String, url: String, snippet: String, citationIndex: Int? = nil, cited: Bool? = nil, publishedDate: String? = nil, searchScore: Double? = nil) {
        self.id = id
        self.title = title
        self.url = url
        self.snippet = snippet
        self.citationIndex = citationIndex
        self.cited = cited
        self.publishedDate = publishedDate
        self.searchScore = searchScore
    }
    
    // Stable UI identity for legacy sources. Never used as an authentication token.
    private static func stableID(_ value:String) -> UUID {
        var x:UInt64 = 14695981039346656037, y:UInt64 = 1099511628211
        for byte in value.utf8 {
            x = (x ^ UInt64(byte)) &* 1099511628211
            y = (y &* 131) &+ UInt64(byte)
        }
        var b = (0..<16).map { UInt8(truncatingIfNeeded: ($0 < 8 ? x : y) >> (($0 % 8) * 8)) }
        b[6] = (b[6] & 15) | 128
        b[8] = (b[8] & 63) | 128
        return UUID(uuid:(b[0],b[1],b[2],b[3],b[4],b[5],b[6],b[7],b[8],b[9],b[10],b[11],b[12],b[13],b[14],b[15]))
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.title = try container.decode(String.self, forKey: .title)
        self.url = try container.decode(String.self, forKey: .url)
        let rawID = try? container.decode(String.self,forKey:.id)
        self.id = rawID.flatMap(UUID.init(uuidString:)) ?? Self.stableID(url + "|" + (rawID ?? ""))
        self.snippet = try container.decode(String.self, forKey: .snippet)
        self.citationIndex = try container.decodeIfPresent(Int.self, forKey: .citationIndex)
        self.cited = try container.decodeIfPresent(Bool.self, forKey: .cited)
        self.publishedDate = try? container.decodeIfPresent(String.self, forKey: .publishedDate)
        self.searchScore = try? container.decodeIfPresent(Double.self, forKey: .searchScore)
    }
}

enum MessageRole: String, Codable {
    case user
    case assistant
    case system
}

private extension KeyedDecodingContainer {
    func historyDate(_ key: Key, fallback: @autoclosure () -> Date) throws -> Date {
        guard contains(key), try !decodeNil(forKey:key) else { return fallback() }
        do { return try decode(Date.self,forKey:key) }
        catch {
            if let value = try? decode(String.self,forKey:key) {
                let parser = ISO8601DateFormatter()
                if let result = parser.date(from:value) { return result }
                parser.formatOptions.insert(.withFractionalSeconds)
                if let result = parser.date(from:value) { return result }
            }
            throw error
        }
    }
}

struct ChatAttachment: Identifiable, Codable, Hashable {
    var id: UUID
    let fileName: String
    let mimeType: String
    private var inlineBinary: String?
    private var binaryURL: URL?
    var base64Data: String? { inlineBinary ?? binaryBytes?.base64EncodedString() }
    var binaryBytes: Data? {
        if let data = inlineBinary { return Data(base64Encoded:data) }
        guard let url = binaryURL else { return nil }
        return try? Data(contentsOf:url,options:.mappedIfSafe)
    }
    var hasInlineData: Bool { inlineBinary != nil }
    var hasBinary: Bool { inlineBinary != nil || binaryURL != nil }
    var binaryID: String? { binaryURL?.lastPathComponent }

    func hash(into hasher: inout Hasher) { hasher.combine(id); hasher.combine(updatedAt) }
    static let directoryKey = CodingUserInfoKey(rawValue:"OmniLocalHistory")!
    func onDisk(in directory:URL) throws -> Self {
        if binaryURL?.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path { return self }
        guard hasBinary else { return self }
        guard let bytes = binaryBytes else { throw CocoaError(.fileReadCorruptFile) }
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        var copy = self
        let url = directory.appendingPathComponent(UUID().uuidString)
        try bytes.write(to:url,options:.atomic)
        copy.binaryURL = url
        copy.inlineBinary = nil
        return copy
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy:CodingKeys.self)
        try c.encode(id,forKey:.id)
        try c.encode(fileName,forKey:.fileName)
        try c.encode(mimeType,forKey:.mimeType)
        try c.encode(updatedAt,forKey:.updatedAt)
        try c.encodeIfPresent(textContent,forKey:.textContent)
        if let url = binaryURL, let dir = encoder.userInfo[Self.directoryKey] as? URL,
           url.deletingLastPathComponent().standardizedFileURL.path == dir.standardizedFileURL.path {
            try c.encode(url.lastPathComponent,forKey:.binaryID)
        } else if hasBinary {
            guard let data = base64Data else { throw CocoaError(.fileReadCorruptFile) }
            try c.encode(data,forKey:.base64Data)
        }
    }
    let textContent: String?
    var updatedAt: Date
    
    var isImage: Bool {
        mimeType.lowercased().hasPrefix("image/")
    }
    
    var isPDF: Bool {
        mimeType.lowercased() == "application/pdf"
    }
    
    enum CodingKeys: String, CodingKey {
        case id, fileName, mimeType, base64Data, textContent, updatedAt, binaryID
    }
    
    init(
        id: UUID = UUID(),
        fileName: String,
        mimeType: String,
        base64Data: String?,
        textContent: String?,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.fileName = fileName
        self.mimeType = mimeType
        self.inlineBinary = base64Data
        self.textContent = textContent
        self.updatedAt = updatedAt
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        self.fileName = try container.decode(String.self, forKey: .fileName)
        self.mimeType = try container.decode(String.self, forKey: .mimeType)
        self.inlineBinary = try container.decodeIfPresent(String.self, forKey: .base64Data)
        if let ref = try container.decodeIfPresent(String.self,forKey:.binaryID) {
            guard let dir = decoder.userInfo[Self.directoryKey] as? URL, let uuid = UUID(uuidString:ref),
                  ref == uuid.uuidString, inlineBinary == nil else { throw CocoaError(.fileReadCorruptFile) }
            binaryURL = dir.appendingPathComponent(ref)
        }
        self.textContent = try container.decodeIfPresent(String.self, forKey: .textContent)
        self.updatedAt = try container.historyDate(.updatedAt, fallback: Date())
    }
}

// MARK: - Форматы и карточки сгенерированных офисных документов (.docx, .xlsx, .pdf)
enum ExportFileFormat: String, Codable, CaseIterable, Identifiable, Hashable {
    case pdf
    case docx
    case xlsx
    case pptx
    case zip
    
    var id: String { rawValue }
    
    var fileExtension: String { rawValue }
    
    var displayName: String {
        switch self {
        case .pdf: return "PDF документ"
        case .docx: return "Word (.docx)"
        case .xlsx: return "Excel (.xlsx)"
        case .pptx: return "PowerPoint (.pptx)"
        case .zip: return "Архив ZIP"
        }
    }
    
    var shortBadge: String {
        rawValue.uppercased()
    }
    
    var iconSystemName: String {
        switch self {
        case .pdf: return "doc.richtext.fill"
        case .docx: return "doc.text.fill"
        case .xlsx: return "tablecells.fill"
        case .pptx: return "rectangle.on.rectangle"
        case .zip: return "doc.zipper"
        }
    }
    
    var tintColor: Color {
        switch self {
        case .pdf: return .red
        case .docx: return .blue
        case .xlsx: return .green
        case .pptx: return .orange
        case .zip: return .purple
        }
    }
}

struct GeneratedDocument: Identifiable, Codable, Hashable {
    var id: UUID
    let fileName: String
    let displayTitle: String
    let format: ExportFileFormat
    let sizeBytes: Int64
    let createdAt: Date
    var updatedAt: Date
    
    static var documentsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("GeneratedDocuments", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }
    
    var fileURL: URL {
        let safe = !fileName.isEmpty && fileName != "." && fileName != ".." && !fileName.contains("/") && !fileName.contains("\\") && !fileName.contains("\0")
        return Self.documentsDirectory.appendingPathComponent(safe ? fileName : "invalid-\(id.uuidString)")
    }
    
    var fileExists: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }
    
    var formattedSize: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: max(sizeBytes, 0))
    }
    
    enum CodingKeys: String, CodingKey {
        case id, fileName, displayTitle, format, sizeBytes, createdAt, updatedAt
    }
    
    init(
        id: UUID = UUID(),
        fileName: String,
        displayTitle: String,
        format: ExportFileFormat,
        sizeBytes: Int64,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.fileName = fileName
        self.displayTitle = displayTitle
        self.format = format
        self.sizeBytes = sizeBytes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        self.fileName = try container.decode(String.self, forKey: .fileName)
        self.displayTitle = (try? container.decode(String.self, forKey: .displayTitle)) ?? fileName
        self.format = (try? container.decode(ExportFileFormat.self, forKey: .format)) ?? .pdf
        self.sizeBytes = (try? container.decode(Int64.self, forKey: .sizeBytes)) ?? 0
        let created = try container.historyDate(.createdAt, fallback: Date())
        self.createdAt = created
        self.updatedAt = try container.historyDate(.updatedAt, fallback: created)
    }
}

// MARK: - Промежуточные ответы агентов Консилиума
struct ConsiliumAgentThought: Identifiable, Codable, Hashable {
    var id: UUID
    let roleTitle: String
    let modelId: String
    let content: String
    var updatedAt: Date
    
    enum CodingKeys: String, CodingKey {
        case id, roleTitle, modelId, content, updatedAt
    }
    
    init(
        id: UUID = UUID(),
        roleTitle: String,
        modelId: String,
        content: String,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.roleTitle = roleTitle
        self.modelId = modelId
        self.content = content
        self.updatedAt = updatedAt
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        self.roleTitle = try container.decode(String.self, forKey: .roleTitle)
        self.modelId = try container.decode(String.self, forKey: .modelId)
        self.content = try container.decode(String.self, forKey: .content)
        self.updatedAt = try container.historyDate(.updatedAt, fallback: Date())
    }
}

struct ChatMessage: Identifiable, Codable, Hashable {
    var id: UUID
    let role: MessageRole
    var content: String
    let timestamp: Date
    var updatedAt: Date
    var agentName: String?
    var sources: [SearchSource]?
    var attachments: [ChatAttachment]?
    var consiliumThoughts: [ConsiliumAgentThought]?
    var generatedDocuments: [GeneratedDocument]?
    var projectID: UUID?
    var recalledChats: [UUID]?
    var imageGenerationPrompt: String?
    
    enum CodingKeys: String, CodingKey {
        case id, role, content, timestamp, updatedAt, agentName, sources, attachments, consiliumThoughts, generatedDocuments, imageGenerationPrompt, recalledChats, projectID
    }
    
    init(
        id: UUID = UUID(),
        role: MessageRole,
        content: String,
        timestamp: Date = Date(),
        updatedAt: Date? = nil,
        agentName: String? = nil,
        sources: [SearchSource]? = nil,
        attachments: [ChatAttachment]? = nil,
        consiliumThoughts: [ConsiliumAgentThought]? = nil,
        generatedDocuments: [GeneratedDocument]? = nil,
        recalledChats: [UUID]? = nil,
        imageGenerationPrompt: String? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
        self.updatedAt = updatedAt ?? timestamp
        self.agentName = agentName
        self.sources = sources
        self.attachments = attachments
        self.consiliumThoughts = consiliumThoughts
        self.generatedDocuments = generatedDocuments
        self.recalledChats = recalledChats
        self.imageGenerationPrompt = imageGenerationPrompt
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        self.role = try container.decode(MessageRole.self, forKey: .role)
        self.content = try container.decode(String.self, forKey: .content)
        let ts = try container.historyDate(.timestamp, fallback: Date())
        self.timestamp = ts
        self.updatedAt = try container.historyDate(.updatedAt, fallback: ts)
        self.agentName = try container.decodeIfPresent(String.self, forKey: .agentName)
        self.sources = try container.decodeIfPresent([SearchSource].self, forKey: .sources)
        self.attachments = try container.decodeIfPresent([ChatAttachment].self, forKey: .attachments)
        self.consiliumThoughts = try container.decodeIfPresent([ConsiliumAgentThought].self, forKey: .consiliumThoughts)
        self.generatedDocuments = try container.decodeIfPresent([GeneratedDocument].self, forKey: .generatedDocuments)
        self.projectID = try container.decodeIfPresent(UUID.self,forKey:.projectID)
        self.recalledChats = try container.decodeIfPresent([UUID].self, forKey:.recalledChats)
        self.imageGenerationPrompt = try container.decodeIfPresent(String.self, forKey: .imageGenerationPrompt)
    }
}

struct ChatSession: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var messages: [ChatMessage]
    
    enum CodingKeys: String, CodingKey {
        case id, title, createdAt, updatedAt, messages
    }
    
    init(
        id: UUID = UUID(),
        title: String = "Новый диалог",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        messages: [ChatMessage] = []
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        self.title = (try? container.decode(String.self, forKey: .title)) ?? "Новый диалог"
        let updated = try container.historyDate(.updatedAt, fallback: Date())
        self.updatedAt = updated
        self.createdAt = try container.historyDate(.createdAt, fallback: updated)
        self.messages = try container.decodeIfPresent([ChatMessage].self, forKey: .messages) ?? []
    }
}

// Disk references are private to the history decoder. Cloud and ZIP payloads never select paths.
enum ChatHistoryFiles {
    static func folder(_ url:URL) -> URL { url.appendingPathExtension("attachments") }
    static func read(_ bytes:Data, at url:URL) throws -> [ChatSession] {
        let decoder = JSONDecoder()
        decoder.userInfo[ChatAttachment.directoryKey] = folder(url)
        return try decoder.decode([ChatSession].self,from:bytes)
    }
    static func needsMigration(_ sessions:[ChatSession]) -> Bool {
        sessions.contains { $0.messages.contains { $0.attachments?.contains(where: { $0.hasInlineData }) == true } }
    }
    // Called on the serial history queue. Publish JSON only after all binary writes have succeeded.
    static func write(_ source:[ChatSession], at url:URL) throws -> [ChatSession] {
        let dir = folder(url)
        var snapshot = source
        var live = Set<String>()
        for i in snapshot.indices {
            for j in snapshot[i].messages.indices {
                guard let files = snapshot[i].messages[j].attachments else { continue }
                let migrated = try files.map { try $0.onDisk(in:dir) }
                live.formUnion(migrated.compactMap(\.binaryID))
                if files != migrated { snapshot[i].messages[j].attachments = migrated }
            }
        }
        let encoder = JSONEncoder()
        encoder.userInfo[ChatAttachment.directoryKey] = dir
        try encoder.encode(snapshot).write(to:url,options:.atomic)
        // Grace period for previews, cloud transfers and pending drafts. Never sweep a different account.
        let fm = FileManager.default
        if let files = try? fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:[.contentModificationDateKey]) {
            for file in files where UUID(uuidString:file.lastPathComponent) != nil && !live.contains(file.lastPathComponent) {
                if let date = try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate,
                   date.timeIntervalSinceNow < -86400 { try? fm.removeItem(at:file) }
            }
        }
        return snapshot
    }
}

struct LocalModelPreset: Identifiable, Hashable {
    var id: String { fileName }
    let name: String
    let fileName: String
    let sizeLabel: String
    let estimatedSizeBytes: Int64
    let description: String
    let downloadURL: String
    
    static let presets: [LocalModelPreset] = [
        LocalModelPreset(
            name: "Gemma 3 4B IT (Q4_K_M)",
            fileName: "gemma-3-4b-it-Q4_K_M.gguf",
            sizeLabel: "~2.5 ГБ",
            estimatedSizeBytes: 2_490_000_000,
            description: "Основная рекомендуемая модель от Google: сильный русский, логика и стабильная работа на iPhone",
            downloadURL: "https://huggingface.co/unsloth/gemma-3-4b-it-GGUF/resolve/main/gemma-3-4b-it-Q4_K_M.gguf?download=true"
        ),
        LocalModelPreset(
            name: "Gemma 3 1B IT (Q4_K_M)",
            fileName: "gemma-3-1b-it-Q4_K_M.gguf",
            sizeLabel: "~0.8 ГБ",
            estimatedSizeBytes: 810_000_000,
            description: "Сверхлёгкая и мгновенная модель Google — работает даже на iPhone с минимальным запасом ОЗУ",
            downloadURL: "https://huggingface.co/unsloth/gemma-3-1b-it-GGUF/resolve/main/gemma-3-1b-it-Q4_K_M.gguf?download=true"
        ),
        LocalModelPreset(
            name: "Llama 3.2 3B Instruct (Q4_K_M)",
            fileName: "Llama-3.2-3B-Instruct-Q4_K_M.gguf",
            sizeLabel: "~2.0 ГБ",
            estimatedSizeBytes: 2_020_000_000,
            description: "Быстрая компактная альтернатива от Meta",
            downloadURL: "https://huggingface.co/bartowski/Llama-3.2-3B-Instruct-GGUF/resolve/main/Llama-3.2-3B-Instruct-Q4_K_M.gguf?download=true"
        )
    ]
}

// MARK: - Человеческие названия моделей и фирменные значки вендоров
struct ModelBrandInfo: Hashable {
    let vendorName: String
    let shortModelName: String
    let iconSystemName: String
    let brandColor: Color
    let isFreeTier: Bool
    
    var fullDisplayName: String {
        shortModelName
    }
}

enum ModelBrandFormatter {
    private final class CachedBrand: NSObject {
        let info: ModelBrandInfo
        init(_ info: ModelBrandInfo) { self.info = info }
    }
    private static let cache: NSCache<NSString, CachedBrand> = {
        let cache = NSCache<NSString, CachedBrand>()
        cache.countLimit = 4096
        return cache
    }()
    static func invalidateCatalog() { cache.removeAllObjects() }
    static func format(_ rawIdentifier: String) -> ModelBrandInfo {
        let key = rawIdentifier as NSString
        if let cached = cache.object(forKey: key) { return cached.info }
        let info = uncachedFormat(rawIdentifier)
        cache.setObject(CachedBrand(info), forKey: key)
        return info
    }
    private static func uncachedFormat(_ rawIdentifier: String) -> ModelBrandInfo {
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
        
        if let title = AnyModelCatalog.title(trimmed) {
            let vendor = AnyModelCatalog.vendor(trimmed)
            let style = vendorStyle(for: vendor.lowercased(), isCloudFallback: false)
            return ModelBrandInfo(vendorName: style.name == "Облако" ? vendor : style.name, shortModelName: title, iconSystemName: style.icon, brandColor: style.color, isFreeTier: AnyModelRegistry.shared.route(trimmed).map(\.free) ?? (AnyModelCatalog.text.contains(trimmed) && !AnyModelCatalog.paid.contains(trimmed)))
        }
        let lowerTrimmed = trimmed.lowercased()
        let isFree = AnyModelCatalog.isFreeRouter(trimmed)
        
        if lowerTrimmed == "openrouter/free" {
            return ModelBrandInfo(
                vendorName: "OpenRouter",
                shortModelName: "Авто-выбор",
                iconSystemName: "wand.and.stars",
                brandColor: .mint,
                isFreeTier: isFree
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
        
        let ignoredTokens: Set<String> = [
            "instruct", "it", "chat", "gguf", "fp8", "bf16",
            "q4_k_m", "q4_k_s", "q5_k_m", "q8_0", "q4_0", "q3_k_m", "iq4_xs",
            "a3b", "a22b"
        ]
        
        modelSlug = modelSlug.replacingOccurrences(of: #"(?i)[-_ ](?:i?q[0-9]+(?:[-_][a-z0-9]+)*|bf16|fp16|fp8)$"#, with: "", options: .regularExpression)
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
            if lower.range(of: #"^\d+(\.\d+)?b$"#, options: .regularExpression) != nil {
                return lower.uppercased()
            }
            switch lower {
            case "gpt": return "GPT"
            case "vl": return "VL"
            case "r1": return "R1"
            case "intellect": return "INTELLECT"
            case "v3": return "V3"
            case "o1", "o3", "o4": return lower.uppercased()
            case "ai": return "AI"
            case "lfm": return "LFM"
            case "glm": return "GLM"
            case "ernie": return "ERNIE"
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
        
        var cleanModelName = formattedWords.isEmpty ? modelSlug : formattedWords.joined(separator: " ")
        cleanModelName = cleanModelName.replacingOccurrences(of: #"(?i)\s+generate\s+\d{3}$"#, with: "", options: .regularExpression)
        if cleanModelName.lowercased().contains("ministral") {
            cleanModelName = cleanModelName.replacingOccurrences(of: #"(?i)^(?:mistral )?ministral 3 (\d+B)(?:.*)$"#, with: "Ministral $1", options: .regularExpression)
        }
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
        if lower.contains("gemini") || lower.contains("gemma") || lower.contains("imagen") || lower.contains("veo") { return "google" }
        if lower.contains("llama") { return "meta-llama" }
        if lower.contains("qwen") { return "qwen" }
        if lower.contains("nemotron") { return "nvidia" }
        if lower.contains("deepseek") { return "deepseek" }
        if lower.contains("claude") { return "anthropic" }
        if lower.contains("gpt") || lower.hasPrefix("o1") || lower.hasPrefix("o3") || lower.hasPrefix("o4") { return "openai" }
        if lower.contains("mistral") || lower.contains("ministral") || lower.contains("mixtral") { return "mistralai" }
        if lower.contains("grok") { return "x-ai" }
        if lower.contains("lfm") { return "liquid" }
        if lower.contains("glm") { return "z-ai" }
        return isLocal ? "local" : "cloud-unknown"
    }
    
    private static func vendorStyle(for provider: String, isCloudFallback: Bool) -> (name: String, icon: String, color: Color) {
        switch ModelCatalogPolicy.vendorKey(provider) {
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
        case "prime-intellect":
            return ("Prime Intellect", "cpu", Color.teal)
        case "particle-ai":
            return ("Particle AI", "atom", Color.teal)
        case "recursive":
            return ("Recursive", "arrow.triangle.2.circlepath", Color.teal)
        case "moonshot-ai": return ("Moonshot AI", "moon.stars", Color.teal)
        case "reka-ai": return ("Reka AI", "cloud.fill", Color.teal)
        case "bytedance": return ("ByteDance", "waveform", Color.teal)
        case "cognitive-computations": return ("Cognitive Computations", "cpu", Color.teal)
        case "ibm-granite": return ("IBM Granite", "cpu", Color.blue)
        case "minimax": return ("MiniMax", "waveform", Color.teal)
        case "baidu": return ("Baidu", "b.circle", Color.blue)
        case "scaledown": return ("ScaleDown", "arrow.down.right", Color.teal)
        case "авто-выбор":
            return ("Авто-выбор", "wand.and.stars", Color.mint)
        case "openrouter":
            return ("OpenRouter", "arrow.triangle.branch", Color.mint)
        case "local":
            return ("Локально", "iphone", Color.orange)
        default:
            if isCloudFallback {
                let prettyVendor = ModelCatalogPolicy.vendorKey(provider).split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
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
            case NSURLErrorNetworkConnectionLost:
                return "Связь с сервером прервалась (−1005). Провайдер мог принять запрос. Проверьте расход перед повтором."
            case NSURLErrorDataNotAllowed:
                return "Передача данных для приложения запрещена (−1020). Проверьте настройки сотовой связи."
            case NSURLErrorNotConnectedToInternet:
                return "Нет подключения к интернету. Проверьте Wi-Fi или мобильную сеть."
            case NSURLErrorTimedOut:
                return "Нейросеть отвечает слишком долго (таймаут). Попробуйте повторить запрос."
            case NSURLErrorCancelled:
                return "Запрос был отменён."
            default:
                return "Сбой сетевого соединения. Попробуйте ещё раз через пару секунд."
            }
        }
        
        if nsError.domain == "AnyModel", ![401, 402, 403, 404, 429].contains(nsError.code) { return nsError.localizedDescription }
        let rawText = error.localizedDescription
        let httpCode = (["HTTP","AnyModel"].contains(nsError.domain) && (400...599).contains(nsError.code)) ? nsError.code : nil
        return humanReadable(rawMessage: rawText, statusCode: httpCode)
    }
    
    static func humanReadable(rawMessage: String, statusCode: Int? = nil) -> String {
        let lower = rawMessage.lowercased()
        
        let retrySeconds = extractRetrySeconds(from: rawMessage)
        let waitHint = retrySeconds.map { " Подождите \($0) сек. и попробуйте снова." } ?? " Подождите пару секунд и повторите запрос."
        
        if let statusCode, (500...599).contains(statusCode) {
            return "Временный сбой сервиса (HTTP \(statusCode)). Попробуйте позже или выберите другую модель."
        }
        if statusCode == 429 || lower.contains("\"code\":429") || lower.contains("rate-limited") || lower.contains("rate limit") || lower.contains("overloaded") || lower.contains("quota exceeded") || lower.contains("resource_exhausted") {
            return "Достигнут лимит запросов или токенов API. Если исчерпана дневная квота, потребуется её обновление или другая модель.\(waitHint)"
        }
        
        if statusCode == 402 || lower.contains("\"code\":402") || lower.contains("insufficient credits") || lower.contains("payment required") || lower.contains("more credits") {
            return "API отклонил запрос по условиям оплаты (402). Проверьте баланс и тариф модели."
        }
        
        if statusCode == 401 || statusCode == 403 || lower.contains("\"code\":401") || lower.contains("\"code\":403") || lower.contains("invalid api key") || lower.contains("unauthorized") || lower.contains("api_key_invalid") {
            return "Неверный API-ключ или нет доступа к этой модели. Проверьте ключ в разделе «Настройки»."
        }
        
        if statusCode == 404 || lower.contains("\"code\":404") || lower.contains("no endpoints found") || lower.contains("model not found") || lower.contains("is not found") {
            return "Выбранная модель сейчас недоступна у провайдера. Обновите список доступных моделей или выберите другую в настройках."
        }
        
        if statusCode == 413 || lower.contains("context length") || lower.contains("maximum context") || lower.contains("too many tokens") {
            return "Запрос или прикреплённый файл слишком большой для этой модели. Сократите текст или начните новый диалог."
        }
        
        let isServerStatus = statusCode.map { (500...599).contains($0) } ?? false
        if isServerStatus || lower.contains("bad gateway") || lower.contains("service unavailable") || lower.contains("internal server error") {
            return "Временный сбой на стороне сервера нейросети. Повторите запрос через несколько секунд."
        }
        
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
