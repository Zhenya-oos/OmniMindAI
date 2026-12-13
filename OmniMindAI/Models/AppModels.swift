import Foundation
import UIKit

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
    var id = UUID()
    let title: String
    let url: String
    let snippet: String
    
    enum CodingKeys: String, CodingKey {
        case title, url
        case snippet = "content"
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
        mimeType.hasPrefix("image/")
    }
    
    var isPDF: Bool {
        mimeType == "application/pdf"
    }
}

struct ChatMessage: Identifiable, Codable, Hashable {
    var id = UUID()
    let role: MessageRole
    var content: String
    let timestamp: Date
    var agentName: String?
    var sources: [SearchSource]?
    var attachments: [ChatAttachment]?
    
    init(
        id: UUID = UUID(),
        role: MessageRole,
        content: String,
        timestamp: Date = Date(),
        agentName: String? = nil,
        sources: [SearchSource]? = nil,
        attachments: [ChatAttachment]? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
        self.agentName = agentName
        self.sources = sources
        self.attachments = attachments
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
    let id = UUID()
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
