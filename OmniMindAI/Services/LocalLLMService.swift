import Foundation
import LLM

@MainActor
final class LocalLLMService: ObservableObject {
    static let shared = LocalLLMService()

    @Published var isLoaded: Bool = false
    @Published var loadedModelName: String? = nil
    @Published var isDownloading: Bool = false
    @Published var downloadProgress: Double = 0.0
    @Published var downloadingModelID: String? = nil

    private var bot: LLM?

    private init() {}

    var modelsDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("LocalModels", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    func localURL(for preset: LocalModelPreset) -> URL {
        modelsDirectory.appendingPathComponent(preset.fileName)
    }

    func isModelDownloaded(_ preset: LocalModelPreset) -> Bool {
        FileManager.default.fileExists(atPath: localURL(for: preset).path)
    }

    func deleteModel(_ preset: LocalModelPreset) {
        if loadedModelName == preset.name {
            unloadModel()
        }
        try? FileManager.default.removeItem(at: localURL(for: preset))
        objectWillChange.send()
    }

    func unloadModel() {
        bot = nil
        isLoaded = false
        loadedModelName = nil
    }

    func loadModel(_ preset: LocalModelPreset) async throws {
        let url = localURL(for: preset)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw NSError(domain: "LocalLLM", code: 404, userInfo: [NSLocalizedDescriptionKey: "Файл модели не найден. Сначала скачайте модель."])
        }

        unloadModel()

        let systemPrompt = "Ты — OmniMind AI, локальный интеллектуальный ассистент на iPhone 16 Pro Max. Отвечай точно, структурированно и на русском языке."
        guard let instance = LLM(from: url, template: .chatML(systemPrompt)) else {
            throw NSError(domain: "LocalLLM", code: 500, userInfo: [NSLocalizedDescriptionKey: "Не удалось инициализировать GGUF-модель."])
        }

        self.bot = instance
        self.isLoaded = true
        self.loadedModelName = preset.name
    }

    func generate(prompt: String, onToken: @escaping @MainActor (String) -> Void) async throws -> String {
        guard let bot = self.bot else {
            throw NSError(domain: "LocalLLM", code: 400, userInfo: [NSLocalizedDescriptionKey: "Локальная модель не загружена в память. Выберите модель во вкладке «Модели»."])
        }

        var accumulated = ""
        bot.update = { outputDelta in
            if let delta = outputDelta {
                Task { @MainActor in
                    accumulated += delta
                    onToken(accumulated)
                }
            }
        }

        await bot.respond(to: prompt)
        let finalOutput = bot.output.trimmingCharacters(in: .whitespacesAndNewlines)
        return finalOutput.isEmpty ? accumulated : finalOutput
    }

    func downloadModel(_ preset: LocalModelPreset) async throws {
        guard !isDownloading else { return }
        isDownloading = true
        downloadingModelID = preset.id
        downloadProgress = 0.0

        defer {
            isDownloading = false
            downloadingModelID = nil
        }

        let destination = localURL(for: preset)
        let (asyncBytes, response) = try await URLSession.shared.bytes(from: preset.downloadURL)
        let totalLength = response.expectedContentLength

        var data = Data()
        if totalLength > 0 {
            data.reserveCapacity(Int(totalLength))
        }

        var downloaded: Int64 = 0
        var lastUpdate = Date()

        for try await byte in asyncBytes {
            data.append(byte)
            downloaded += 1
            if downloaded % 65536 == 0 {
                let now = Date()
                if now.timeIntervalSince(lastUpdate) >= 0.15, totalLength > 0 {
                    lastUpdate = now
                    downloadProgress = Double(downloaded) / Double(totalLength)
                }
            }
        }

        try data.write(to: destination, options: .atomic)
        downloadProgress = 1.0
        objectWillChange.send()
    }
}
