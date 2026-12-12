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

struct ChatMessage: Identifiable {
    let id = UUID()
    let role: MessageRole
    var content: String
    let timestamp: Date = Date()
    var sources: [SearchSource] = []
    var generatedImage: UIImage? = nil
    var generatedVideoURL: URL? = nil
    var agentBadge: String? = nil
    var isStreaming: Bool = false
}

enum MessageRole {
    case user
    case assistant
    case system
}

struct LocalModelPreset: Identifiable {
    let id: String
    let name: String
    let subtitle: String
    let fileName: String
    let downloadURL: URL
    let sizeDescription: String

    static let presets: [LocalModelPreset] = [
        LocalModelPreset(
            id: "qwen2.5-3b",
            name: "Qwen 2.5 3B Instruct (Q4_K_M)",
            subtitle: "Оптимальный баланс скорости и логики для A18 Pro",
            fileName: "qwen2.5-3b-instruct-q4_k_m.gguf",
            downloadURL: URL(string: "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf")!,
            sizeDescription: "~2.1 ГБ"
        ),
        LocalModelPreset(
            id: "qwen2.5-7b",
            name: "Qwen 2.5 7B Instruct (Q4_K_M)",
            subtitle: "Максимальный интеллект для физики, математики и кода",
            fileName: "qwen2.5-7b-instruct-q4_k_m.gguf",
            downloadURL: URL(string: "https://huggingface.co/Qwen/Qwen2.5-7B-Instruct-GGUF/resolve/main/qwen2.5-7b-instruct-q4_k_m.gguf")!,
            sizeDescription: "~4.7 ГБ"
        ),
        LocalModelPreset(
            id: "llama3.2-3b",
            name: "Llama 3.2 3B Instruct (Q4_K_M)",
            subtitle: "Быстрая компактная модель от Meta",
            fileName: "Llama-3.2-3B-Instruct-Q4_K_M.gguf",
            downloadURL: URL(string: "https://huggingface.co/bartowski/Llama-3.2-3B-Instruct-GGUF/resolve/main/Llama-3.2-3B-Instruct-Q4_K_M.gguf")!,
            sizeDescription: "~2.0 ГБ"
        )
    ]
}

struct CouncilResponse {
    let architect: String
    let critic: String
    let synthesizer: String
}
