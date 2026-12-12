import Foundation
import SwiftUI

@MainActor
final class AppViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = [
        ChatMessage(
            role: .assistant,
            content: "Привет! Я **OmniMind AI** — твой персональный ИИ-центр на iPhone 16 Pro Max.\n\nВыбери режим вверху:\n• **Локальный ИИ** — офлайн-генерация прямо на чипе A18 Pro\n• **Gemini Cloud** — облачный интеллект + живой поиск в интернете\n• **Консилиум ИИ** — спор трёх нейроагентов для максимально точных ответов",
            agentBadge: "Система готова"
        )
    ]

    @Published var selectedMode: AIMode = .cloud
    @Published var useWebSearch: Bool = true
    @Published var inputText: String = ""
    @Published var isGenerating: Bool = false
    @Published var statusBanner: String? = nil

    @Published var geminiAPIKey: String = KeychainService.shared.get(.geminiAPIKey)
    @Published var tavilyAPIKey: String = KeychainService.shared.get(.tavilyAPIKey)
    @Published var selectedGeminiModel: String = "gemini-2.5-flash"

    func saveKeys() {
        KeychainService.shared.save(geminiAPIKey, for: .geminiAPIKey)
        KeychainService.shared.save(tavilyAPIKey, for: .tavilyAPIKey)
    }

    func clearChat() {
        messages.removeAll()
    }

    func sendMessage() async {
        let query = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !isGenerating else { return }

        inputText = ""
        isGenerating = true
        statusBanner = nil

        let userMsg = ChatMessage(role: .user, content: query)
        messages.append(userMsg)

        var assistantMsg = ChatMessage(role: .assistant, content: "", isStreaming: true)
        messages.append(assistantMsg)
        let assistantIndex = messages.count - 1

        do {
            var webContext: String? = nil
            var foundSources: [SearchSource] = []

            if useWebSearch && selectedMode != .local {
                statusBanner = "Поиск актуальных данных в сети (Tavily)..."
                if !tavilyAPIKey.isEmpty {
                    let searchRes = try await TavilyService.shared.search(query: query, apiKey: tavilyAPIKey)
                    webContext = searchRes.context
                    foundSources = searchRes.sources
                }
            }

            switch selectedMode {
            case .local:
                statusBanner = "Генерация на чипе A18 Pro..."
                messages[assistantIndex].agentBadge = LocalLLMService.shared.loadedModelName ?? "Локальная модель"
                let response = try await LocalLLMService.shared.generate(prompt: query) { partial in
                    self.messages[assistantIndex].content = partial
                }
                messages[assistantIndex].content = response
                messages[assistantIndex].isStreaming = false

            case .cloud:
                statusBanner = "Генерация ответа (\(selectedGeminiModel))..."
                messages[assistantIndex].agentBadge = selectedGeminiModel
                let finalPrompt: String
                if let ctx = webContext {
                    finalPrompt = "Используй приведенные ниже свежие данные из интернета для точного ответа.\n\n\(ctx)\n\nВопрос пользователя: \(query)"
                } else {
                    finalPrompt = query
                }

                let response = try await GeminiService.shared.generateText(
                    prompt: finalPrompt,
                    systemInstruction: "Ты — продвинутый ИИ-ассистент OmniMind. Отвечай четко, по делу, с использованием Markdown, на русском языке.",
                    model: selectedGeminiModel,
                    apiKey: geminiAPIKey
                )
                messages[assistantIndex].content = response
                messages[assistantIndex].sources = foundSources
                messages[assistantIndex].isStreaming = false

            case .council:
                messages[assistantIndex].agentBadge = "Консилиум 3 агентов"
                let council = try await GeminiService.shared.runCouncil(
                    userQuery: query,
                    webContext: webContext,
                    apiKey: geminiAPIKey
                ) { stage in
                    self.statusBanner = stage
                }

                let formatted = """
                ### Итоговый вердикт Синтезатора
                \(council.synthesizer)

                ---
                <details>
                <summary>Позиция Архитектора и замечания Критика</summary>

                **Архитектор:**
                \(council.architect)

                **Критик:**
                \(council.critic)
                </details>
                """
                messages[assistantIndex].content = formatted
                messages[assistantIndex].sources = foundSources
                messages[assistantIndex].isStreaming = false
            }
        } catch {
            messages[assistantIndex].content = "⚠️ Ошибка: \(error.localizedDescription)"
            messages[assistantIndex].isStreaming = false
        }

        statusBanner = nil
        isGenerating = false
    }
}
