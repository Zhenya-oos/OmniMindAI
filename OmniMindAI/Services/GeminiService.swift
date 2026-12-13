import Foundation
import UIKit

struct GeminiAvailableModels {
    let textModels: [String]
    let imageModels: [String]
    let videoModels: [String]
}

final class GeminiService {
    static let shared = GeminiService()
    private init() {}
    
    private let baseURL = "https://generativelanguage.googleapis.com/v1beta"
    
    // MARK: - 1. Загрузка живого списка моделей (ListModels)
    func fetchAvailableModels(apiKey: String) async throws -> GeminiAvailableModels {
        guard !apiKey.isEmpty else {
            throw NSError(domain: "GeminiService", code: 401, userInfo: [NSLocalizedDescriptionKey: "Не указан Gemini API Key"])
        }
        
        guard let url = URL(string: "\(baseURL)/models?key=\(apiKey)&pageSize=100") else {
            throw URLError(.badURL)
        }
        
        let (data, response) = try await URLSession.shared.data(from: url)
        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            let errorText = String(data: data, encoding: .utf8) ?? "HTTP \(httpResponse.statusCode)"
            throw NSError(domain: "GeminiService", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: errorText])
        }
        
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let modelsArray = json["models"] as? [[String: Any]] else {
            throw NSError(domain: "GeminiService", code: 500, userInfo: [NSLocalizedDescriptionKey: "Не удалось разобрать список моделей"])
        }
        
        var textModels: [String] = []
        var imageModels: [String] = []
        var videoModels: [String] = []
        
        for item in modelsArray {
            guard let fullName = item["name"] as? String else { continue }
            let cleanName = fullName.replacingOccurrences(of: "models/", with: "")
            let methods = item["supportedGenerationMethods"] as? [String] ?? []
            let lower = cleanName.lowercased()
            
            if methods.contains("predictLongRunning") || lower.contains("veo") {
                videoModels.append(cleanName)
            } else if methods.contains("predict") || lower.contains("imagen") || lower.contains("image") {
                imageModels.append(cleanName)
            } else if methods.contains("generateContent") && lower.contains("gemini") && !lower.contains("embedding") && !lower.contains("aqa") {
                textModels.append(cleanName)
            }
        }
        
        if textModels.isEmpty {
            textModels = ["gemini-3.5-flash-lite", "gemini-2.5-flash", "gemini-2.5-pro"]
        }
        if imageModels.isEmpty {
            imageModels = ["imagen-3.0-generate-002", "gemini-2.5-flash-image"]
        }
        if videoModels.isEmpty {
            videoModels = ["veo-2.0-generate-001"]
        }
        
        return GeminiAvailableModels(
            textModels: textModels.sorted(by: >),
            imageModels: imageModels.sorted(by: >),
            videoModels: videoModels.sorted(by: >)
        )
    }
    
    // MARK: - 2. Генерация ответа с полной памятью диалога, вложениями и профилем пользователя
    func generateChatResponse(
        messages: [ChatMessage],
        model: String,
        apiKey: String,
        userProfile: String,
        searchContext: String? = nil,
        extraSystemPrompt: String? = nil
    ) async throws -> String {
        guard !apiKey.isEmpty else {
            throw NSError(domain: "GeminiService", code: 401, userInfo: [NSLocalizedDescriptionKey: "Добавьте Gemini API Key во вкладке Настройки."])
        }
        
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "models/", with: "")
        guard let url = URL(string: "\(baseURL)/models/\(cleanModel):generateContent?key=\(apiKey)") else {
            throw URLError(.badURL)
        }
        
        // Собираем системную инструкцию (долгосрочная память + роль агента при консилиуме)
        var systemParts: [String] = []
        let trimmedProfile = userProfile.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedProfile.isEmpty {
            systemParts.append("Постоянная информация о пользователе (учитывай это в ответах):\n\(trimmedProfile)")
        }
        if let extra = extraSystemPrompt, !extra.isEmpty {
            systemParts.append(extra)
        }
        
        // Преобразуем всю историю текущего чата в формат Gemini API
        var contents: [[String: Any]] = []
        let validMessages = messages.filter { $0.role != .system }
        
        for (index, msg) in validMessages.enumerated() {
            let apiRole = (msg.role == .user) ? "user" : "model"
            var parts: [[String: Any]] = []
            
            // Добавляем вложения (Фото, PDF, текстовые файлы)
            if let attachments = msg.attachments {
                for attachment in attachments {
                    if let base64 = attachment.base64Data, !base64.isEmpty {
                        parts.append([
                            "inlineData": [
                                "mimeType": attachment.mimeType,
                                "data": base64
                            ]
                        ])
                    } else if let fileText = attachment.textContent, !fileText.isEmpty {
                        parts.append([
                            "text": "📎 Прикреплённый файл «\(attachment.fileName)»:\n```\n\(fileText)\n```"
                        ])
                    }
                }
            }
            
            var messageText = msg.content
            // К последнему сообщению пользователя приклеиваем результаты живого поиска Tavily, если он включён
            if index == validMessages.count - 1, msg.role == .user, let searchContext = searchContext, !searchContext.isEmpty {
                messageText += "\n\n[Актуальные данные из интернета (Tavily Search)]:\n\(searchContext)\n\nИспользуй эти свежие данные в ответе и ссылайся на факты из них."
            }
            
            if !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                parts.append(["text": messageText])
            }
            
            if !parts.isEmpty {
                // Gemini требует чередования ролей user / model; если идут подряд две одинаковые роли, объединяем parts
                if let lastRole = contents.last?["role"] as? String, lastRole == apiRole,
                   var lastParts = contents.last?["parts"] as? [[String: Any]] {
                    lastParts.append(contentsOf: parts)
                    contents[contents.count - 1]["parts"] = lastParts
                } else {
                    contents.append([
                        "role": apiRole,
                        "parts": parts
                    ])
                }
            }
        }
        
        var body: [String: Any] = [
            "contents": contents,
            "generationConfig": [
                "temperature": 0.7,
                "maxOutputTokens": 8192
            ]
        ]
        
        if !systemParts.isEmpty {
            body["systemInstruction"] = [
                "parts": [
                    ["text": systemParts.joined(separator: "\n\n")]
                ]
            ]
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 90
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            let errorText = String(data: data, encoding: .utf8) ?? "Ошибка HTTP \(httpResponse.statusCode)"
            throw NSError(domain: "GeminiService", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: errorText])
        }
        
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let firstCandidate = candidates.first,
              let content = firstCandidate["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            let raw = String(data: data, encoding: .utf8) ?? "Пустой ответ от сервера"
            throw NSError(domain: "GeminiService", code: 500, userInfo: [NSLocalizedDescriptionKey: raw])
        }
        
        let replyText = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
        return replyText.isEmpty ? "Модель вернула пустой ответ." : replyText
    }
    
    // MARK: - 3. Генерация изображений (поддерживает и Imagen :predict, и Gemini Image :generateContent)
    func generateImage(prompt: String, aspectRatio: String, model: String, apiKey: String) async throws -> UIImage {
        guard !apiKey.isEmpty else {
            throw NSError(domain: "GeminiService", code: 401, userInfo: [NSLocalizedDescriptionKey: "Добавьте Gemini API Key во вкладке Настройки."])
        }
        
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "models/", with: "")
        
        // Вариант А: если выбрана модель семейства Gemini (например, gemini-2.5-flash-image / gemini-2.0-flash-exp-image-generation)
        if cleanModel.lowercased().contains("gemini") {
            guard let url = URL(string: "\(baseURL)/models/\(cleanModel):generateContent?key=\(apiKey)") else {
                throw URLError(.badURL)
            }
            
            let body: [String: Any] = [
                "contents": [
                    ["parts": [["text": "\(prompt) (aspect ratio: \(aspectRatio))"]]]
                ],
                "generationConfig": [
                    "responseModalities": ["IMAGE", "TEXT"]
                ]
            ]
            
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.timeoutInterval = 90
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            
            let (data, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
                let errorText = String(data: data, encoding: .utf8) ?? "Ошибка HTTP \(httpResponse.statusCode)"
                throw NSError(domain: "GeminiService", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: errorText])
            }
            
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let candidates = json["candidates"] as? [[String: Any]],
               let content = candidates.first?["content"] as? [String: Any],
               let parts = content["parts"] as? [[String: Any]] {
                for part in parts {
                    if let inlineData = part["inlineData"] as? [String: Any],
                       let base64 = inlineData["data"] as? String,
                       let imgData = Data(base64Encoded: base64),
                       let image = UIImage(data: imgData) {
                        return image
                    }
                }
            }
            let raw = String(data: data, encoding: .utf8) ?? "Не удалось извлечь изображение"
            throw NSError(domain: "GeminiService", code: 500, userInfo: [NSLocalizedDescriptionKey: raw])
        }
        
        // Вариант Б: классический Imagen (:predict)
        guard let url = URL(string: "\(baseURL)/models/\(cleanModel):predict?key=\(apiKey)") else {
            throw URLError(.badURL)
        }
        
        let body: [String: Any] = [
            "instances": [
                ["prompt": prompt]
            ],
            "parameters": [
                "sampleCount": 1,
                "aspectRatio": aspectRatio
            ]
        ]
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 90
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            let errorText = String(data: data, encoding: .utf8) ?? "Ошибка HTTP \(httpResponse.statusCode)"
            throw NSError(domain: "GeminiService", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: errorText])
        }
        
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let predictions = json["predictions"] as? [[String: Any]],
              let first = predictions.first,
              let base64 = first["bytesBase64Encoded"] as? String,
              let imgData = Data(base64Encoded: base64),
              let image = UIImage(data: imgData) else {
            let raw = String(data: data, encoding: .utf8) ?? "Не удалось декодировать изображение"
            throw NSError(domain: "GeminiService", code: 500, userInfo: [NSLocalizedDescriptionKey: raw])
        }
        
        return image
    }
    
    // MARK: - 4. Генерация видео (Veo)
    func generateVideo(prompt: String, aspectRatio: String, model: String, apiKey: String) async throws -> URL {
        guard !apiKey.isEmpty else {
            throw NSError(domain: "GeminiService", code: 401, userInfo: [NSLocalizedDescriptionKey: "Добавьте Gemini API Key во вкладке Настройки."])
        }
        
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "models/", with: "")
        guard let url = URL(string: "\(baseURL)/models/\(cleanModel):predictLongRunning?key=\(apiKey)") else {
            throw URLError(.badURL)
        }
        
        let body: [String: Any] = [
            "instances": [
                ["prompt": prompt]
            ],
            "parameters": [
                "aspectRatio": aspectRatio
            ]
        ]
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            let errorText = String(data: data, encoding: .utf8) ?? "Ошибка HTTP \(httpResponse.statusCode)"
            throw NSError(domain: "GeminiService", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: errorText])
        }
        
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let operationName = json["name"] as? String else {
            let raw = String(data: data, encoding: .utf8) ?? "Не получено имя операции Veo"
            throw NSError(domain: "GeminiService", code: 500, userInfo: [NSLocalizedDescriptionKey: raw])
        }
        
        // Ожидание завершения рендеринга (до 3 минут)
        for _ in 0..<36 {
            try await Task.sleep(nanoseconds: 5_000_000_000)
            guard let pollURL = URL(string: "\(baseURL)/\(operationName)?key=\(apiKey)") else { continue }
            let (pollData, _) = try await URLSession.shared.data(from: pollURL)
            if let pollJSON = try JSONSerialization.jsonObject(with: pollData) as? [String: Any] {
                if let err = pollJSON["error"] as? [String: Any], let msg = err["message"] as? String {
                    throw NSError(domain: "GeminiService", code: 500, userInfo: [NSLocalizedDescriptionKey: msg])
                }
                if let done = pollJSON["done"] as? Bool, done {
                    if let resp = pollJSON["response"] as? [String: Any],
                       let genResp = resp["generateVideoResponse"] as? [String: Any],
                       let samples = genResp["generatedSamples"] as? [[String: Any]],
                       let videoObj = samples.first?["video"] as? [String: Any],
                       let uri = videoObj["uri"] as? String {
                        let separator = uri.contains("?") ? "&" : "?"
                        if let downloadURL = URL(string: "\(uri)\(separator)key=\(apiKey)") {
                            let (videoBytes, _) = try await URLSession.shared.data(from: downloadURL)
                            let localURL = FileManager.default.temporaryDirectory.appendingPathComponent("veo_\(UUID().uuidString).mp4")
                            try videoBytes.write(to: localURL)
                            return localURL
                        }
                    }
                    throw NSError(domain: "GeminiService", code: 500, userInfo: [NSLocalizedDescriptionKey: "Видео готово, но ссылка не найдена в ответе."])
                }
            }
        }
        
        throw NSError(domain: "GeminiService", code: 408, userInfo: [NSLocalizedDescriptionKey: "Превышено время ожидания генерации видео."])
    }
}
