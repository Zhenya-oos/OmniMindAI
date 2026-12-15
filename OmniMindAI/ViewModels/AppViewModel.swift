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
    @Published var councilStatusText: String? = nil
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
    @Published var availableOpenRouterModels: [String] = ["openrouter/free"] + OpenRouterService.defaultFreeModels + OpenRouterService.defaultProModels
    @Published var isConnectingOpenRouter: Bool = false
    @Published var openRouterStatusMessage: String?
    
    // Надёжный бесплатный пул (:free + openrouter/free)
    @Published var councilArchitectModel: String = "nvidia/nemotron-3-super-120b-a12b:free"
    @Published var councilCriticModel: String = "nvidia/nemotron-3-nano-30b-a3b:free"
    @Published var councilSynthesizerModel: String = "openrouter/free"
    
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
            availableOpenRouterModels = orList.contains("openrouter/free") ? orList : (["openrouter/free"] + orList)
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
        guard !isConnectingOpenRouter else { return }
        isConnectingOpenRouter = true
        openRouterStatusMessage = nil
        
        do {
            let key = try await OpenRouterService.shared.authenticateWithPKCE()
            openRouterApiKey = key
            saveSettings()
            openRouterStatusMessage = "OpenRouter успешно подключён! Ключ сохранён в Keychain."
            isConnectingOpenRouter = false
            await refreshOpenRouterModels()
        } catch {
            isConnectingOpenRouter = false
            openRouterStatusMessage = APIErrorMapper.humanReadable(error)
        }
    }
    
    func disconnectOpenRouter() {
        openRouterApiKey = ""
        KeychainService.shared.delete(for: .openRouterAPIKey)
        openRouterStatusMessage = "OpenRouter отключён."
    }
    
    func refreshOpenRouterModels() async {
        guard !isConnectingOpenRouter else { return }
        isConnectingOpenRouter = true
        defer { isConnectingOpenRouter = false }
        
        do {
            let fetched = try await OpenRouterService.shared.fetchAvailableModels()
            if !fetched.isEmpty {
                let merged = fetched.contains("openrouter/free") ? fetched : (["openrouter/free"] + fetched)
                availableOpenRouterModels = merged
                UserDefaults.standard.set(merged, forKey: "omnimind_openrouter_models_list")
                openRouterStatusMessage = "Загружено \(merged.count) моделей OpenRouter (бесплатные :free в начале списка)."
            }
        } catch {
            openRouterStatusMessage = APIErrorMapper.humanReadable(error)
        }
    }
    
    func applyFreeCouncilPreset() {
        councilArchitectModel = "nvidia/nemotron-3-super-120b-a12b:free"
        councilCriticModel = "nvidia/nemotron-3-nano-30b-a3b:free"
        councilSynthesizerModel = "openrouter/free"
        saveSettings()
        openRouterStatusMessage = "Установлен бесплатный состав ($0): Nemotron Super + Nemotron Nano + Авто-выбор."
    }
    
    func applyProCouncilPreset() {
        councilArchitectModel = "google/gemini-2.5-pro"
        councilCriticModel = "anthropic/claude-3.7-sonnet"
        councilSynthesizerModel = "openai/gpt-4o"
        saveSettings()
        openRouterStatusMessage = "Установлен Pro-состав: Gemini 2.5 Pro + Claude 3.7 Sonnet + GPT-4o."
    }
    
    func refreshGoogleModels() async {
        guard !isRefreshingModels else { return }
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
            modelsStatusMessage = APIErrorMapper.humanReadable(error)
        }
    }
    
    // MARK: - Управление историей чатов (с защитой резервной копии и фоновой записью)
    func loadSessions() {
        let fileExists = FileManager.default.fileExists(atPath: sessionsFileURL.path)
        if fileExists, let data = try? Data(contentsOf: sessionsFileURL) {
            if let decoded = try? JSONDecoder().decode([ChatSession].self, from: data), !decoded.isEmpty {
                sessions = decoded.sorted(by: { $0.updatedAt > $1.updatedAt })
                currentSessionID = sessions[0].id
                return
            } else if !data.isEmpty {
                // Сохраняем повреждённый или старый файл в резервную копию, чтобы не потерять историю
                let backupName = "omnimind_sessions_backup_\(Int(Date().timeIntervalSince1970)).json"
                let backupURL = sessionsFileURL.deletingLastPathComponent().appendingPathComponent(backupName)
                try? FileManager.default.copyItem(at: sessionsFileURL, to: backupURL)
            }
        }
        
        let initial = ChatSession(title: "Новый диалог")
        sessions = [initial]
        currentSessionID = initial.id
        saveSessions()
    }
    
    func saveSessions() {
        let snapshot = sessions
        let targetURL = sessionsFileURL
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: targetURL, options: .atomic)
            }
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
            current
