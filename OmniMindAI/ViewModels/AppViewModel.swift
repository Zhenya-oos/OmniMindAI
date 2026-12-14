import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppViewModel: ObservableObject {
    // MARK: - Чаты и история диалогов
    @Published var sessions: [ChatSession] = []
    @Published var currentSessionID: UUID = UUID()
    
    var currentMessages: [ChatMessage] {
        sessions.first(where: { $0.id == currentSessionID })?.messages ?? []
    }
    
    var currentSessionTitle: String {
        sessions.first(where: { $0.id == currentSessionID })?.title ?? "OmniMind AI"
    }
    
    // MARK: - Режим работы и ввод
    @Published var selectedMode: AIMode = .cloud {
        didSet {
            if selectedMode == .local {
                Task {
                    await LocalLLMService.shared.autoLoadLastModelIfNeeded()
                }
            }
        }
    }
    @Published var inputText: String = ""
    @Published var isWebSearchEnabled: Bool = true
    @Published var tavilySearchDepth: TavilySearchDepth = .basic {
        didSet {
            UserDefaults.standard.set(tavilySearchDepth.rawValue, forKey: "omnimind_tavily_depth")
        }
    }
    @Published var isSending: Bool = false
    @Published var pendingAttachments: [ChatAttachment] = []
    
    // MARK: - API Ключи и Долгосрочная память
    @Published var geminiApiKey: String = ""
    @Published var tavilyApiKey: String = ""
    @Published var openRouterApiKey: String = ""
    @Published var userProfile: String = ""
    
    // MARK: - Актуальные модели Google
    @Published var selectedTextModel: String = "gemini-3.5-flash-lite"
    @Published var selectedImageModel: String = "imagen-3.0-generate-002"
    @Published var selectedVideoModel: String = "veo-2.0-generate-001"
    
    @Published var availableTextModels: [String] = [
        "gemini-3.5-flash-lite",
        "gemini-2.5-flash",
        "gemini-2.5-pro",
        "gemini-2.0-flash"
    ]
    @Published var availableImageModels: [String] = [
        "imagen-3.0-generate-002",
        "gemini-2.5-flash-image"
    ]
    @Published var availableVideoModels: [String] = [
        "veo-2.0-generate-001"
    ]
    @Published var isRefreshingModels: Bool = false
    @Published var modelsStatusMessage: String?
    
    // MARK: - OpenRouter и Консилиум (3 настраиваемые роли)
    @Published var availableOpenRouterModels: [String] = OpenRouterService.defaultFreeModels + OpenRouterService.defaultProModels
    @Published var isConnectingOpenRouter: Bool = false
    @Published var openRouterStatusMessage: String?
    
    // По умолчанию стоят бесплатные модели (:free), чтобы Консилиум работал даже с $0 на балансе
    @Published var councilArchitectModel: String = "google/gemma-3-27b-it:free"
    @Published var councilCriticModel: String = "meta-llama/llama-3.3-70b-instruct:free"
    @Published var councilSynthesizerModel: String = "qwen/qwen3-32b:free"
    
    // MARK: - Медиа-студия
    @Published var studioPrompt: String = ""
    @Published var studioAspectRatio: String = "1:1"
    @Published var generatedImage: UIImage?
    @Published var generatedVideoURL: URL?
    @Published var isGeneratingMedia: Bool = false
    @Published var studioError: String?
    
    private let sessionsFileURL: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("omnimind_sessions.json")
    }()
    
    init() {
        loadSettings()
        loadSessions()
        if selectedMode == .local {
            Task {
                await LocalLLMService.shared.autoLoadLastModelIfNeeded()
            }
        }
    }
    
    // MARK: - Настройки и KeychainService
    func loadSettings() {
        geminiApiKey = KeychainService.shared.read(for: .geminiAPIKey) ?? ""
        tavilyApiKey = KeychainService.shared.read(for: .tavilyAPIKey) ?? ""
        openRouterApiKey = KeychainService.shared.read(for: .openRouterAPIKey) ?? ""
        userProfile = UserDefaults.standard.string(forKey: "omnimind_user_profile") ?? ""
        
        if let savedDepth = UserDefaults.standard.string(forKey: "omnimind_tavily_depth"),
           let parsedDepth = TavilySearchDepth(rawValue: savedDepth) {
            tavilySearchDepth = parsedDepth
        }
        if let savedText = UserDefaults.standard.string(forKey: "omnimind_text_model"), !savedText.isEmpty {
            selectedTextModel = savedText
        }
        if let savedImg = UserDefaults.standard.string(forKey: "omnimind_image_model"), !savedImg.isEmpty {
            selectedImageModel = savedImg
        }
        if let savedVid = UserDefaults.standard.string(forKey: "omnimind_video_model"), !savedVid.isEmpty {
            selectedVideoModel = savedVid
        }
        if let savedTextList = UserDefaults.standard.stringArray(forKey: "omnimind_text_models_list"), !savedTextList.isEmpty {
            availableTextModels = savedTextList
        }
        if let savedImgList = UserDefaults.standard.stringArray(forKey: "omnimind_image_models_list"), !savedImgList.isEmpty {
            availableImageModels = savedImgList
        }
        if let savedVidList = UserDefaults.standard.stringArray(forKey: "omnimind_video_models_list"), !savedVidList.isEmpty {
            availableVideoModels = savedVidList
        }
        
        // Настройки ролей Консилиума
        if let arch = UserDefaults.standard.string(forKey: "omnimind_council_architect"), !arch.isEmpty {
            councilArchitectModel = arch
        }
        if let crit = UserDefaults.standard.string(forKey: "omnimind_council_critic"), !crit.isEmpty {
            councilCriticModel = crit
        }
        if let synth = UserDefaults.standard.string(forKey: "omnimind_council_synthesizer"), !synth.isEmpty {
            councilSynthesizerModel = synth
        }
        if let orList = UserDefaults.standard.stringArray(forKey: "omnimind_openrouter_models_list"), !orList.isEmpty {
            availableOpenRouterModels = orList
        }
    }
    
    func saveSettings() {
        KeychainService.shared.save(geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: .geminiAPIKey)
        KeychainService.shared.save(tavilyApiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: .tavilyAPIKey)
        KeychainService.shared.save(openRouterApiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: .openRouterAPIKey)
        UserDefaults.standard.set(userProfile, forKey: "omnimind_user_profile")
        UserDefaults.standard.set(selectedTextModel, forKey: "omnimind_text_model")
        UserDefaults.standard.set(selectedImageModel, forKey: "omnimind_image_model")
        UserDefaults.standard.set(selectedVideoModel, forKey: "omnimind_video_model")
        UserDefaults.standard.set(councilArchitectModel, forKey: "omnimind_council_architect")
        UserDefaults.standard.set(councilCriticModel, forKey: "omnimind_council_critic")
        UserDefaults.standard.set(councilSynthesizerModel, forKey: "omnimind_council_synthesizer")
    }
    
    // MARK: - OpenRouter OAuth PKCE и пресеты Консилиума
    func connectOpenRouterInOneClick() async {
        isConnectingOpenRouter = true
        openRouterStatusMessage = nil
        defer { isConnectingOpenRouter = false }
        
        do {
            let key = try await OpenRouterService.shared.authenticateWithPKCE()
            openRouterApiKey = key
            saveSettings()
            openRouterStatusMessage = "OpenRouter успешно подключён! Ключ сохранён в Keychain."
            await refreshOpenRouterModels()
        } catch {
            openRouterStatusMessage = "Ошибка входа: \(error.localizedDescription)"
        }
    }
    
    func disconnectOpenRouter() {
        openRouterApiKey = ""
        KeychainService.shared.delete(for: .openRouterAPIKey)
        openRouterStatusMessage = "OpenRouter отключён."
    }
    
    func refreshOpenRouterModels() async {
        isConnectingOpenRouter = true
        defer { isConnectingOpenRouter = false }
        
        do {
            let fetched = try await OpenRouterService.shared.fetchAvailableModels()
            if !fetched.isEmpty {
                availableOpenRouterModels = fetched
                UserDefaults.standard.set(fetched, forKey: "omnimind_openrouter_models_list")
                openRouterStatusMessage = "Загружено \(fetched.count) моделей OpenRouter (бесплатные :free в начале списка)."
            }
        } catch {
            openRouterStatusMessage = "Ошибка загрузки моделей: \(error.localizedDescription)"
        }
    }
    
    func applyFreeCouncilPreset() {
        councilArchitectModel = "google/gemma-3-27b-it:free"
        councilCriticModel = "meta-llama/llama-3.3-70b-instruct:free"
        councilSynthesizerModel = "qwen/qwen3-32b:free"
        saveSettings()
        openRouterStatusMessage = "Установлен бесплатный состав ($0): Gemma 3 + Llama 3.3 + Qwen 3."
    }
    
    func applyProCouncilPreset() {
        councilArchitectModel = "google/gemini-2.5-pro"
        councilCriticModel = "anthropic/claude-3.7-sonnet"
        councilSynthesizerModel = "openai/gpt-4o"
        saveSettings()
        openRouterStatusMessage = "Установлен Pro-состав: Gemini 2.5 Pro + Claude 3.7 Sonnet + GPT-4o."
    }
    
    func refreshGoogleModels() async {
        saveSettings()
        isRefreshingModels = true
        modelsStatusMessage = nil
        defer { isRefreshingModels = false }
        
        do {
            let result = try await GeminiService.shared.fetchAvailableModels(apiKey: geminiApiKey)
            availableTextModels = result.textModels
            availableImageModels = result.imageModels
            availableVideoModels = result.videoModels
            
            if !availableTextModels.contains(selectedTextModel), let first = availableTextModels.first {
                selectedTextModel = first
            }
            if !availableImageModels.contains(selectedImageModel), let first = availableImageModels.first {
                selectedImageModel = first
            }
            if !availableVideoModels.contains(selectedVideoModel), let first = availableVideoModels.first {
                selectedVideoModel = first
            }
            
            UserDefaults.standard.set(availableTextModels, forKey: "omnimind_text_models_list")
            UserDefaults.standard.set(availableImageModels, forKey: "omnimind_image_models_list")
            UserDefaults.standard.set(availableVideoModels, forKey: "omnimind_video_models_list")
            saveSettings()
            
            modelsStatusMessage = "Загружено моделей: \(availableTextModels.count) чат, \(availableImageModels.count) фото, \(availableVideoModels.count) видео."
        } catch {
            modelsStatusMessage = "Ошибка: \(error.localizedDescription)"
        }
    }
    
    // MARK: - Управление историей чатов
    func loadSessions() {
        if let data = try? Data(contentsOf: sessionsFileURL),
           let decoded = try? JSONDecoder().decode([ChatSession].self, from: data),
           !decoded.isEmpty {
            sessions = decoded.sorted(by: { $0.updatedAt > $1.updatedAt })
            currentSessionID = sessions[0].id
        } else {
            let initial = ChatSession(title: "Новый диалог")
            sessions = [initial]
            currentSessionID = initial.id
            saveSessions()
        }
    }
    
    func saveSessions() {
        if let data = try? JSONEncoder().encode(sessions) {
            try? data.write(to: sessionsFileURL, options: .atomic)
        }
    }
    
    func createNewChat() {
        if let current = sessions.first(where: { $0.id == currentSessionID }), current.messages.isEmpty {
            pendingAttachments.removeAll()
            return
        }
        let newSession = ChatSession(title: "Новый диалог")
        sessions.insert(newSession, at: 0)
        currentSessionID = newSession.id
        pendingAttachments.removeAll()
        saveSessions()
    }
    
    func selectChat(_ session: ChatSession) {
        currentSessionID = session.id
        pendingAttachments.removeAll()
    }
    
    func deleteChat(_ session: ChatSession) {
        sessions.removeAll { $0.id == session.id }
        if sessions.isEmpty {
            let fresh = ChatSession(title: "Новый диалог")
            sessions = [fresh]
            currentSessionID = fresh.id
        } else if currentSessionID == session.id {
            currentSessionID = sessions[0].id
        }
        saveSessions()
    }
    
    private func appendMessage(_ message: ChatMessage) {
        guard let idx = sessions.firstIndex(where: { $0.id == currentSessionID }) else { return }
        if sessions[idx].messages.isEmpty && message.role == .user {
            let cleanTitle = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanTitle.isEmpty {
                sessions[idx].title = String(cleanTitle.prefix(42))
            } else if let firstFile = message.attachments?.first?.fileName {
                sessions[idx].title = "📎 \(firstFile)"
            }
        }
        sessions[idx].messages.append(message)
        sessions[idx].updatedAt = Date()
        
        let updated = sessions.remove(at: idx)
        sessions.insert(updated, at: 0)
        saveSessions()
    }
    
    // MARK: - Работа с вложениями (Фото, PDF, файлы)
    func addImageAttachment(data: Data) {
        guard let uiImage = UIImage(data: data),
              let jpegData = uiImage.jpegData(compressionQuality: 0.8) else { return }
        let attachment = ChatAttachment(
            fileName: "Фото_\(Int(Date().timeIntervalSince1970)).jpg",
            mimeType: "image/jpeg",
            base64Data: jpegData.base64EncodedString(),
            textContent: nil
        )
        pendingAttachments.append(attachment)
    }
    
    func addFileAttachment(url: URL) {
        let secured = url.startAccessingSecurityScopedResource()
        defer {
            if secured { url.stopAccessingSecurityScopedResource() }
        }
        
        guard let data = try? Data(contentsOf: url) else { return }
        let fileName = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        
        if ext == "pdf" {
            let attachment = ChatAttachment(
                fileName: fileName,
                mimeType: "application/pdf",
                base64Data: data.base64EncodedString(),
                textContent: nil
            )
            pendingAttachments.append(attachment)
        } else if ["jpg", "jpeg", "png", "webp", "heic"].contains(ext) {
            addImageAttachment(data: data)
        } else {
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            let trimmedText = String(text.prefix(120_000))
            let attachment = ChatAttachment(
                fileName: fileName,
                mimeType: "text/plain",
                base64Data: nil,
                textContent: trimmedText
            )
            pendingAttachments.append(attachment)
        }
    }
    
    func removeAttachment(_ attachment: ChatAttachment) {
        pendingAttachments.removeAll { $0.id == attachment.id }
    }
    
    // MARK: - Вспомогательные хелперы времени и контекста поиска
    private func currentDateSystemInstruction() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "EEEE, d MMMM yyyy 'г.', HH:mm (zzzz)"
        return "Текущие дата и время на устройстве пользователя: \(formatter.string(from: Date())). Ориентируйся на эту дату как на «сегодня»."
    }
    
    private func buildContextualSearchQuery(currentQuery: String, history: [ChatMessage]) -> String {
        let trimmed = currentQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousUserMessages = history.filter { $0.role == .user }
        if trimmed.count < 45, previousUserMessages.count >= 2 {
            let previousTopic = previousUserMessages[previousUserMessages.count - 2].content
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !previousTopic.isEmpty && !TavilyService.shared.shouldSkipSearch(for: previousTopic) {
                let shortTopic = String(previousTopic.prefix(120))
                return "\(shortTopic) — \(trimmed)"
            }
        }
        return trimmed
    }
    
    /// Универсальный вызов агента Консилиума: через OpenRouter (если подключён) или через Google AI Studio (резерв)
    private func runCouncilAgent(
        messages: [ChatMessage],
        openRouterModel: String,
        roleInstruction: String
    ) async throws -> String {
        let trimmedORKey = openRouterApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedORKey.isEmpty {
            return try await OpenRouterService.shared.generateChatResponse(
                messages: messages,
                model: openRouterModel,
                apiKey: trimmedORKey,
                userProfile: userProfile,
                extraSystemPrompt: roleInstruction
            )
        } else {
            return try await GeminiService.shared.generateChatResponse(
                messages: messages,
                model: selectedTextModel,
                apiKey: geminiApiKey,
                userProfile: userProfile,
                extraSystemPrompt: roleInstruction
            )
        }
    }
    
    private func shortModelLabel(_ modelID: String) -> String {
        let raw = modelID.split(separator: "/").last.map(String.init) ?? modelID
        return raw.replacingOccurrences(of: ":free", with: "")
    }
    
    // MARK: - Отправка сообщения
    func sendMessage() async {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let attachmentsToSend = pendingAttachments
        guard !text.isEmpty || !attachmentsToSend.isEmpty else { return }
        guard !isSending else { return }
        
        inputText = ""
        pendingAttachments.removeAll()
        isSending = true
        defer { isSending = false }
        
        let userMsg = ChatMessage(
            role: .user,
            content: text.isEmpty ? "Проанализируй прикреплённые файлы." : text,
            attachments: attachmentsToSend.isEmpty ? nil : attachmentsToSend
        )
        appendMessage(userMsg)
        
        let historyForContext = currentMessages
        let dateInstruction = currentDateSystemInstruction()
        
        switch selectedMode {
        case .local:
            do {
                let reply = try await LocalLLMService.shared.generateResponse(
                    messages: historyForContext,
                    userProfile: userProfile
                )
                appendMessage(ChatMessage(role: .assistant, content: reply, agentName: "Локальный ИИ"))
            } catch {
                appendMessage(ChatMessage(role: .assistant, content: "⚠️ \(error.localizedDescription)"))
            }
            
        case .cloud:
            do {
                var searchContext: String? = nil
                var foundSources: [SearchSource]? = nil
                
                if isWebSearchEnabled && !tavilyApiKey.isEmpty && !text.isEmpty && !TavilyService.shared.shouldSkipSearch(for: text) {
                    let contextualQuery = buildContextualSearchQuery(currentQuery: text, history: historyForContext)
                    let searchResult = try await TavilyService.shared.search(
                        query: contextualQuery,
                        apiKey: tavilyApiKey,
                        depth: tavilySearchDepth
                    )
                    if !searchResult.context.isEmpty {
                        searchContext = searchResult.context
                    }
                    if !searchResult.sources.isEmpty {
                        foundSources = searchResult.sources
                    }
                }
                
                let reply = try await GeminiService.shared.generateChatResponse(
                    messages: historyForContext,
                    model: selectedTextModel,
                    apiKey: geminiApiKey,
                    userProfile: userProfile,
                    searchContext: searchContext,
                    extraSystemPrompt: dateInstruction
                )
                appendMessage(ChatMessage(
                    role: .assistant,
                    content: reply,
                    agentName: selectedTextModel,
                    sources: foundSources
                ))
            } catch {
                appendMessage(ChatMessage(role: .assistant, content: "⚠️ Ошибка: \(error.localizedDescription)"))
            }
            
        case .council:
            do {
                let useOR = !openRouterApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                
                let archLabel = useOR ? "🏛 Архитектор (\(shortModelLabel(councilArchitectModel)))" : "🏛 Архитектор"
                let architectReply = try await runCouncilAgent(
                    messages: historyForContext,
                    openRouterModel: councilArchitectModel,
                    roleInstruction: "\(dateInstruction)\nТы — Агент 1 (Архитектор). Дай глубокий, структурированный и практичный разбор задачи пользователя с учётом контекста диалога и вложений."
                )
                appendMessage(ChatMessage(role: .assistant, content: architectReply, agentName: archLabel))
                
                var criticHistory = historyForContext
                criticHistory.append(ChatMessage(role: .assistant, content: "Мнение Архитектора:\n\(architectReply)"))
                criticHistory.append(ChatMessage(role: .user, content: "Проанализируй ответ Архитектора выше. Найди слабые места, риски, упущенные детали и предложи улучшения."))
                
                let critLabel = useOR ? "🔍 Критик (\(shortModelLabel(councilCriticModel)))" : "🔍 Критик"
                let criticReply = try await runCouncilAgent(
                    messages: criticHistory,
                    openRouterModel: councilCriticModel,
                    roleInstruction: "\(dateInstruction)\nТы — Агент 2 (Критик). Твоя задача — конструктивно выявить риски, ошибки и слепые зоны в предложении Архитектора."
                )
                appendMessage(ChatMessage(role: .assistant, content: criticReply, agentName: critLabel))
                
                var synthHistory = historyForContext
                synthHistory.append(ChatMessage(role: .assistant, content: "Архитектор:\n\(architectReply)\n\nКритик:\n\(criticReply)"))
                synthHistory.append(ChatMessage(role: .user, content: "Объедини лучшие идеи Архитектора и замечания Критика в единый, выверенный финальный ответ."))
                
                let synthLabel = useOR ? "⚡️ Синтезатор (\(shortModelLabel(councilSynthesizerModel)))" : "⚡️ Синтезатор (Итог)"
                let finalReply = try await runCouncilAgent(
                    messages: synthHistory,
                    openRouterModel: councilSynthesizerModel,
                    roleInstruction: "\(dateInstruction)\nТы — Агент 3 (Синтезатор). Сформируй окончательное, чёткое и максимально полезное решение для пользователя."
                )
                appendMessage(ChatMessage(role: .assistant, content: finalReply, agentName: synthLabel))
            } catch {
                appendMessage(ChatMessage(role: .assistant, content: "⚠️ Ошибка Консилиума: \(error.localizedDescription)"))
            }
        }
    }
    
    // MARK: - Медиа-студия
    func createImageInStudio() async {
        let prompt = studioPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        isGeneratingMedia = true
        studioError = nil
        generatedVideoURL = nil
        defer { isGeneratingMedia = false }
        
        do {
            let img = try await GeminiService.shared.generateImage(
                prompt: prompt,
                aspectRatio: studioAspectRatio,
                model: selectedImageModel,
                apiKey: geminiApiKey
            )
            generatedImage = img
        } catch {
            studioError = error.localizedDescription
        }
    }
    
    func createVideoInStudio() async {
        let prompt = studioPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { return }
        isGeneratingMedia = true
        studioError = nil
        generatedImage = nil
        defer { isGeneratingMedia = false }
        
        do {
            let url = try await GeminiService.shared.generateVideo(
                prompt: prompt,
                aspectRatio: studioAspectRatio,
                model: selectedVideoModel,
                apiKey: geminiApiKey
            )
            generatedVideoURL = url
        } catch {
            studioError = error.localizedDescription
        }
    }
}
