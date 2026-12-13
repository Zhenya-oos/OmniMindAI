import Foundation
import LLM

@MainActor
final class LocalLLMService: NSObject, ObservableObject {
    static let shared = LocalLLMService()
    
    @Published var isDownloading: Bool = false
    @Published var downloadingFileName: String?
    @Published var downloadProgress: Double = 0.0
    @Published var downloadedMB: Double = 0.0
    @Published var totalMB: Double = 0.0
    @Published var downloadError: String?
    
    @Published var isModelLoaded: Bool = false
    @Published var loadedModelName: String?
    @Published var isGenerating: Bool = false
    
    private var llm: LLM?
    private var downloadTask: URLSessionDownloadTask?
    private var downloadSession: URLSession?
    private var targetDestinationURL: URL?
    
    private override init() {
        super.init()
        createModelsDirectoryIfNeeded()
    }
    
    var modelsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Models", isDirectory: true)
    }
    
    private func createModelsDirectoryIfNeeded() {
        try? FileManager.default.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
    }
    
    func localFileURL(for fileName: String) -> URL {
        modelsDirectory.appendingPathComponent(fileName)
    }
    
    func isModelDownloaded(_ fileName: String) -> Bool {
        let url = localFileURL(for: fileName)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int64 else {
            return false
        }
        return size > 10_000_000 // больше 10 МБ, чтобы исключить битые HTML-заглушки
    }
    
    func fileSizeLabel(for fileName: String) -> String {
        let url = localFileURL(for: fileName)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int64 else {
            return ""
        }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: size)
    }
    
    func listDownloadedModels() -> [String] {
        createModelsDirectoryIfNeeded()
        let files = (try? FileManager.default.contentsOfDirectory(atPath: modelsDirectory.path)) ?? []
        return files.filter { $0.hasSuffix(".gguf") && isModelDownloaded($0) }.sorted()
    }
    
    // MARK: - Скачивание GGUF с реальным прогрессом и обработкой ошибок
    func downloadModel(preset: LocalModelPreset) {
        guard !isDownloading else { return }
        guard let url = URL(string: preset.downloadURL) else {
            downloadError = "Некорректная ссылка для скачивания."
            return
        }
        
        createModelsDirectoryIfNeeded()
        downloadError = nil
        isDownloading = true
        downloadingFileName = preset.fileName
        downloadProgress = 0.0
        downloadedMB = 0.0
        totalMB = 0.0
        targetDestinationURL = localFileURL(for: preset.fileName)
        
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 3600
        config.waitsForConnectivity = true
        
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        self.downloadSession = session
        
        var request = URLRequest(url: url)
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        
        let task = session.downloadTask(with: request)
        self.downloadTask = task
        task.resume()
    }
    
    func cancelDownload() {
        downloadTask?.cancel()
        downloadSession?.invalidateAndCancel()
        downloadTask = nil
        downloadSession = nil
        isDownloading = false
        downloadingFileName = nil
        downloadProgress = 0.0
    }
    
    // MARK: - Импорт .gguf файла из приложения «Файлы»
    func importModel(from sourceURL: URL) throws {
        createModelsDirectoryIfNeeded()
        let secured = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if secured { sourceURL.stopAccessingSecurityScopedResource() }
        }
        
        let destinationURL = localFileURL(for: sourceURL.lastPathComponent)
        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try FileManager.default.removeItem(at: destinationURL)
        }
        try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
    }
    
    // MARK: - Удаление скачанной модели и освобождение ОЗУ/диска
    func deleteModel(fileName: String) {
        if loadedModelName == fileName {
            llm = nil
            isModelLoaded = false
            loadedModelName = nil
        }
        try? FileManager.default.removeItem(at: localFileURL(for: fileName))
    }
    
    // MARK: - Загрузка весов в Neural Engine / Metal GPU
    func loadModel(fileName: String) async throws {
        let url = localFileURL(for: fileName)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw NSError(domain: "LocalLLM", code: 404, userInfo: [NSLocalizedDescriptionKey: "Файл модели не найден на устройстве."])
        }
        
        llm = nil
        isModelLoaded = false
        loadedModelName = nil
        
        let systemPrompt = "Ты OmniMind AI — полезный и точный локальный ассистент на iPhone. Отвечай на русском языке."
        guard let loaded = LLM(from: url, template: .chatML(systemPrompt)) else {
            throw NSError(domain: "LocalLLM", code: 500, userInfo: [NSLocalizedDescriptionKey: "Не удалось инициализировать GGUF-модель. Проверьте целостность файла или объём свободной ОЗУ."])
        }
        
        self.llm = loaded
        self.isModelLoaded = true
        self.loadedModelName = fileName
    }
    
    // MARK: - Генерация ответа с учётом последних сообщений диалога и профиля пользователя
    func generateResponse(messages: [ChatMessage], userProfile: String) async throws -> String {
        guard let llm = llm, isModelLoaded else {
            throw NSError(domain: "LocalLLM", code: 400, userInfo: [NSLocalizedDescriptionKey: "Локальная модель не загружена. Выберите или скачайте модель во вкладке «Модели»."])
        }
        
        isGenerating = true
        defer { isGenerating = false }
        
        let recentMessages = messages.filter { $0.role != .system }.suffix(12)
        var promptBuilder = ""
        
        let trimmedProfile = userProfile.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedProfile.isEmpty {
            promptBuilder += "[Инструкция о пользователе: \(trimmedProfile)]\n\n"
        }
        
        if recentMessages.count > 1 {
            promptBuilder += "Контекст предыдущих сообщений диалога:\n"
            for msg in recentMessages.dropLast() {
                let speaker = (msg.role == .user) ? "Пользователь" : "Ассистент"
                promptBuilder += "\(speaker): \(msg.content)\n"
            }
            promptBuilder += "\nТекущий запрос пользователя:\n"
        }
        
        if let lastMessage = recentMessages.last {
            promptBuilder += lastMessage.content
            if let attachments = lastMessage.attachments {
                for att in attachments {
                    if let text = att.textContent, !text.isEmpty {
                        promptBuilder += "\n\nФайл «\(att.fileName)»:\n\(text)"
                    } else {
                        promptBuilder += "\n\n[Прикреплён файл \(att.fileName) — для анализа фото и PDF переключитесь на Gemini Cloud]"
                    }
                }
            }
        }
        
        let reply = await llm.respond(to: promptBuilder)
        let cleaned = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Локальная модель не вернула текст. Попробуйте переформулировать запрос." : cleaned
    }
}

extension LocalLLMService: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let downloaded = Double(totalBytesWritten) / 1_048_576.0
        let total = totalBytesExpectedToWrite > 0 ? Double(totalBytesExpectedToWrite) / 1_048_576.0 : 0.0
        let progress = totalBytesExpectedToWrite > 0
            ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            : min(0.95, downloaded / 2100.0)
        
        Task { @MainActor in
            self.downloadedMB = downloaded
            self.totalMB = total
            self.downloadProgress = progress
        }
    }
    
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let tempCopy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".gguf")
        do {
            if FileManager.default.fileExists(atPath: tempCopy.path) {
                try FileManager.default.removeItem(at: tempCopy)
            }
            try FileManager.default.moveItem(at: location, to: tempCopy)
            
            Task { @MainActor in
                defer {
                    self.isDownloading = false
                    self.downloadingFileName = nil
                    self.downloadSession?.finishTasksAndInvalidate()
                    self.downloadSession = nil
                }
                
                guard let dest = self.targetDestinationURL else { return }
                
                if let httpResp = downloadTask.response as? HTTPURLResponse, !(200...299).contains(httpResp.statusCode) {
                    try? FileManager.default.removeItem(at: tempCopy)
                    self.downloadError = "Сервер вернул ошибку HTTP \(httpResp.statusCode). Попробуйте включить VPN или импортировать .gguf через «Файлы»."
                    return
                }
                
                if FileManager.default.fileExists(atPath: dest.path) {
                    try FileManager.default.removeItem(at: dest)
                }
                try FileManager.default.moveItem(at: tempCopy, to: dest)
                self.downloadProgress = 1.0
            }
        } catch {
            Task { @MainActor in
                self.isDownloading = false
                self.downloadingFileName = nil
                self.downloadError = "Ошибка сохранения файла: \(error.localizedDescription)"
            }
        }
    }
    
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error else { return }
        let nsError = error as NSError
        if nsError.code == NSURLErrorCancelled { return }
        
        Task { @MainActor in
            self.isDownloading = false
            self.downloadingFileName = nil
            self.downloadError = "Ошибка сети: \(error.localizedDescription)"
            self.downloadSession?.invalidateAndCancel()
            self.downloadSession = nil
        }
    }
}
