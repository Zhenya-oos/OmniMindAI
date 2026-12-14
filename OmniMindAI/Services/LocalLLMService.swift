import Foundation
import LLM

@MainActor
final class LocalLLMService: NSObject, ObservableObject, URLSessionDownloadDelegate {
    static let shared = LocalLLMService()
    
    @Published var isDownloading: Bool = false
    @Published var downloadProgress: Double = 0.0
    @Published var downloadedMB: Double = 0.0
    @Published var totalMB: Double = 0.0
    @Published var downloadingFileName: String?
    @Published var downloadError: String?
    
    @Published var isModelLoaded: Bool = false
    @Published var loadedModelName: String?
    
    private var llm: LLM?
    private var downloadTask: URLSessionDownloadTask?
    private var activeDestinationURL: URL?
    private let lastModelDefaultsKey = "OmniMind.lastLoadedLocalModel"
    
    private lazy var urlSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()
    
    var modelsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("LocalModels", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }
    
    // MARK: - Список файлов на устройстве
    func listDownloadedModels() -> [String] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: modelsDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return urls
            .filter { $0.pathExtension.lowercased() == "gguf" }
            .map { $0.lastPathComponent }
            .sorted()
    }
    
    func isModelDownloaded(_ fileName: String) -> Bool {
        let url = modelsDirectory.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: url.path)
    }
    
    func fileSizeLabel(for fileName: String) -> String {
        let url = modelsDirectory.appendingPathComponent(fileName)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int64 else {
            return "Неизвестно"
        }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: size)
    }
    
    // MARK: - Загрузка и отмена загрузки (URLSessionDownloadDelegate)
    func downloadModel(preset: LocalModelPreset) {
        guard !isDownloading else { return }
        guard let url = URL(string: preset.downloadURL) else {
            downloadError = "Некорректная ссылка на модель."
            return
        }
        
        let destination = modelsDirectory.appendingPathComponent(preset.fileName)
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        
        isDownloading = true
        downloadProgress = 0.0
        downloadedMB = 0.0
        totalMB = 0.0
        downloadingFileName = preset.fileName
        downloadError = nil
        activeDestinationURL = destination
        
        let task = urlSession.downloadTask(with: url)
        downloadTask = task
        task.resume()
    }
    
    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        isDownloading = false
        downloadProgress = 0.0
        downloadingFileName = nil
    }
    
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        Task { @MainActor in
            self.downloadedMB = Double(totalBytesWritten) / (1024 * 1024)
            if totalBytesExpectedToWrite > 0 {
                self.totalMB = Double(totalBytesExpectedToWrite) / (1024 * 1024)
                self.downloadProgress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            }
        }
    }
    
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let tempCopy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gguf")
        try? FileManager.default.moveItem(at: location, to: tempCopy)
        
        Task { @MainActor in
            defer {
                self.isDownloading = false
                self.downloadTask = nil
                self.downloadingFileName = nil
            }
            
            if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                try? FileManager.default.removeItem(at: tempCopy)
                self.downloadError = "Сервер вернул код \(http.statusCode). Проверьте интернет или ссылку."
                return
            }
            
            guard let destination = self.activeDestinationURL else {
                try? FileManager.default.removeItem(at: tempCopy)
                return
            }
            
            do {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.moveItem(at: tempCopy, to: destination)
                self.downloadProgress = 1.0
            } catch {
                try? FileManager.default.removeItem(at: tempCopy)
                self.downloadError = "Ошибка сохранения файла: \(error.localizedDescription)"
            }
        }
    }
    
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        Task { @MainActor in
            if let error = error as NSError?, error.code != NSURLErrorCancelled {
                self.isDownloading = false
                self.downloadTask = nil
                self.downloadingFileName = nil
                self.downloadError = "Ошибка сети: \(error.localizedDescription)"
            }
        }
    }
    
    // MARK: - Импорт и удаление .gguf
    func importModel(from sourceURL: URL) throws {
        guard sourceURL.pathExtension.lowercased() == "gguf" else {
            throw NSError(domain: "LocalLLM", code: 415, userInfo: [
                NSLocalizedDescriptionKey: "Поддерживаются только файлы моделей в формате .gguf"
            ])
        }
        
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }
        
        let destination = modelsDirectory.appendingPathComponent(sourceURL.lastPathComponent)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destination)
    }
    
    func deleteModel(fileName: String) {
        if loadedModelName == fileName {
            unloadModel()
        }
        if UserDefaults.standard.string(forKey: lastModelDefaultsKey) == fileName {
            UserDefaults.standard.removeObject(forKey: lastModelDefaultsKey)
        }
        let url = modelsDirectory.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: url)
    }
    
    // MARK: - Автоподбор шаблона чата под архитектуру GGUF
    private func detectTemplate(for fileName: String, systemPrompt: String) -> Template {
        let lower = fileName.lowercased()
        
        if lower.contains("gemma") {
            // Gemma 2 / 3 / 4 использует <start_of_turn> / <end_of_turn>
            return .gemma
        } else if lower.contains("llama-3") || lower.contains("llama3") || lower.contains("llama_3") {
            // Llama 3 / 3.1 / 3.2 / 3.3 использует <|start_header_id|> / <|eot_id|>
            return .llama(systemPrompt)
        } else if lower.contains("mistral") || lower.contains("mixtral") {
            return .mistral
        } else if lower.contains("alpaca") {
            return .alpaca(systemPrompt)
        } else {
            // Qwen 2.5 / Qwen 3 / DeepSeek / Yi / Phi используют ChatML (<|im_start|> / <|im_end|>)
            return .chatML(systemPrompt)
        }
    }
    
    // MARK: - Загрузка в ОЗУ (Metal GPU) и автоподгрузка
    func loadModel(fileName: String) async throws {
        let url = modelsDirectory.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw NSError(domain: "LocalLLM", code: 404, userInfo: [NSLocalizedDescriptionKey: "Файл модели не найден на диске."])
        }
        
        unloadModel()
        
        let defaultSystem = "Ты — полезный офлайн-ассистент OmniMind AI на iPhone. Отвечай чётко, по делу и на языке пользователя."
        let template = detectTemplate(for: fileName, systemPrompt: defaultSystem)
        
        guard let instance = LLM(from: url, template: template) else {
            throw NSError(domain: "LocalLLM", code: 500, userInfo: [NSLocalizedDescriptionKey: "Не удалось инициализировать GGUF-модель. Возможно, не хватает свободной ОЗУ или файл повреждён."])
        }
        
        self.llm = instance
        self.loadedModelName = fileName
        self.isModelLoaded = true
        UserDefaults.standard.set(fileName, forKey: lastModelDefaultsKey)
    }
    
    func autoLoadLastModelIfNeeded() async {
        guard !isModelLoaded, llm == nil else { return }
        if let saved = UserDefaults.standard.string(forKey: lastModelDefaultsKey),
           isModelDownloaded(saved) {
            try? await loadModel(fileName: saved)
        } else if let firstAvailable = listDownloadedModels().first {
            try? await loadModel(fileName: firstAvailable)
        }
    }
    
    func unloadModel() {
        llm = nil
        loadedModelName = nil
        isModelLoaded = false
    }
    
    // MARK: - Генерация ответа
    func generateResponse(messages: [ChatMessage], userProfile: String) async throws -> String {
        if llm == nil {
            await autoLoadLastModelIfNeeded()
        }
        guard let llm = llm, let fileName = loadedModelName else {
            throw NSError(domain: "LocalLLM", code: 400, userInfo: [NSLocalizedDescriptionKey: "Локальная модель не загружена. Откройте вкладку «Модели» и нажмите «Загрузить»."])
        }
        
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "EEEE, d MMMM yyyy 'г.', HH:mm"
        let currentDateString = formatter.string(from: Date())
        
        var systemText = """
        Ты — полезный офлайн-ассистент OmniMind AI на iPhone. Отвечай чётко, по делу и на языке пользователя.
        Текущие дата и время на устройстве пользователя: \(currentDateString).
        """
        let trimmedProfile = userProfile.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedProfile.isEmpty {
            systemText += "\nИнформация о пользователе: \(trimmedProfile)"
        }
        
        // Обновляем шаблон и историю диалога в экземпляре LLM под текущую модель
        llm.template = detectTemplate(for: fileName, systemPrompt: systemText)
        
        let allExceptLast = messages.dropLast()
        let recentHistory = allExceptLast.suffix(6)
        llm.history = recentHistory.map { msg in
            Chat(role: msg.role == .user ? .user : .bot, content: msg.content)
        }
        
        guard let lastUserMessage = messages.last(where: { $0.role == .user })?.content else {
            return "Пустой запрос."
        }
        
        await llm.respond(to: lastUserMessage)
        
        var cleaned = llm.output.trimmingCharacters(in: .whitespacesAndNewlines)
        let stopArtifacts = ["<|im_end|>", "<|eot_id|>", "<end_of_turn>", "</s>", "<|endoftext|>"]
        for tag in stopArtifacts {
            if cleaned.hasSuffix(tag) {
                cleaned = String(cleaned.dropLast(tag.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        
        return cleaned.isEmpty ? "Локальная модель не вернула текст. Попробуйте переформулировать запрос." : cleaned
    }
}
