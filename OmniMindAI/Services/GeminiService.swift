import Foundation
import UIKit

final class GeminiService {
    static let shared = GeminiService()
    private init() {}

    func generateText(
        prompt: String,
        systemInstruction: String? = nil,
        model: String = "gemini-2.5-flash",
        apiKey: String
    ) async throws -> String {
        guard !apiKey.isEmpty else {
            throw NSError(domain: "Gemini", code: 401, userInfo: [NSLocalizedDescriptionKey: "Не задан Gemini API Key в настройках."])
        }

        let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent?key=\(apiKey)"
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "Gemini", code: 400, userInfo: [NSLocalizedDescriptionKey: "Некорректный URL модели Gemini."])
        }

        var payload: [String: Any] = [
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": prompt]]
                ]
            ]
        ]

        if let sys = systemInstruction, !sys.isEmpty {
            payload["systemInstruction"] = [
                "parts": [["text": sys]]
            ]
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 60
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let err = String(data: data, encoding: .utf8) ?? "Ошибка Gemini API"
            throw NSError(domain: "Gemini", code: 500, userInfo: [NSLocalizedDescriptionKey: err])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let text = parts.first?["text"] as? String else {
            throw NSError(domain: "Gemini", code: 502, userInfo: [NSLocalizedDescriptionKey: "Пустой ответ от Gemini."])
        }

        return text
    }

    func runCouncil(
        userQuery: String,
        webContext: String?,
        apiKey: String,
        onStageUpdate: @escaping @MainActor (String) -> Void
    ) async throws -> CouncilResponse {
        let contextBlock = webContext.map { "\n\nКонтекст из интернета:\n\($0)" } ?? ""

        await onStageUpdate("Агент 1 (Архитектор) формирует базовое решение...")
        let architectAnswer = try await generateText(
            prompt: "Запрос пользователя: \(userQuery)\(contextBlock)",
            systemInstruction: "Ты — Агент-Архитектор в мультиагентном консилиуме. Дай глубокое, структурированное и технически точное первоначальное решение задачи на русском языке.",
            model: "gemini-2.5-flash",
            apiKey: apiKey
        )

        await onStageUpdate("Агент 2 (Критик) ищет уязвимости и ошибки...")
        let criticAnswer = try await generateText(
            prompt: "Исходный запрос: \(userQuery)\n\nОтвет Архитектора:\n\(architectAnswer)\(contextBlock)",
            systemInstruction: "Ты — Агент-Критик. Найди скрытые ошибки, краевые случаи, логические пробелы и риски в ответе Архитектора. Будь конструктивным и жестким к фактам. Пиши на русском языке.",
            model: "gemini-2.5-flash",
            apiKey: apiKey
        )

        await onStageUpdate("Агент 3 (Синтезатор) объединяет выводы в эталонный ответ...")
        let finalSynthesis = try await generateText(
            prompt: "Запрос: \(userQuery)\n\nПозиция Архитектора:\n\(architectAnswer)\n\nЗамечания Критика:\n\(criticAnswer)\(contextBlock)",
            systemInstruction: "Ты — Главный Синтезатор консилиума. Объедини сильные стороны решения Архитектора и исправь все замечания Критика. Выдай финальный, максимально точный и чистый ответ пользователю на русском языке.",
            model: "gemini-2.5-pro",
            apiKey: apiKey
        )

        return CouncilResponse(
            architect: architectAnswer,
            critic: criticAnswer,
            synthesizer: finalSynthesis
        )
    }

    func generateImage(prompt: String, aspectRatio: String = "1:1", apiKey: String) async throws -> UIImage {
        guard !apiKey.isEmpty else {
            throw NSError(domain: "Gemini", code: 401, userInfo: [NSLocalizedDescriptionKey: "Не задан Gemini API Key в настройках."])
        }

        let endpoint = "https://generativelanguage.googleapis.com/v1beta/models/imagen-3.0-generate-002:predict?key=\(apiKey)"
        guard let url = URL(string: endpoint) else {
            throw NSError(domain: "Imagen", code: 400, userInfo: [NSLocalizedDescriptionKey: "Некорректный URL Imagen."])
        }

        let payload: [String: Any] = [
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
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let err = String(data: data, encoding: .utf8) ?? "Ошибка генерации изображения"
            throw NSError(domain: "Imagen", code: 500, userInfo: [NSLocalizedDescriptionKey: err])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let predictions = json["predictions"] as? [[String: Any]],
              let base64 = predictions.first?["bytesBase64Encoded"] as? String,
              let imgData = Data(base64Encoded: base64),
              let image = UIImage(data: imgData) else {
            throw NSError(domain: "Imagen", code: 502, userInfo: [NSLocalizedDescriptionKey: "Не удалось декодировать изображение."])
        }

        return image
    }

    func generateVideo(
        prompt: String,
        apiKey: String,
        onStatus: @escaping @MainActor (String) -> Void
    ) async throws -> URL {
        guard !apiKey.isEmpty else {
            throw NSError(domain: "Veo", code: 401, userInfo: [NSLocalizedDescriptionKey: "Не задан Gemini API Key в настройках."])
        }

        let startURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/veo-2.0-generate-001:predictLongRunning?key=\(apiKey)")!
        var startRequest = URLRequest(url: startURL)
        startRequest.httpMethod = "POST"
        startRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "instances": [
                ["prompt": prompt]
            ],
            "parameters": [
                "aspectRatio": "16:9",
                "personGeneration": "allow_adult"
            ]
        ]
        startRequest.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (startData, startResp) = try await URLSession.shared.data(for: startRequest)
        guard let http = startResp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let startJson = try JSONSerialization.jsonObject(with: startData) as? [String: Any],
              let operationName = startJson["name"] as? String else {
            let err = String(data: startData, encoding: .utf8) ?? "Ошибка запуска генерации видео Veo"
            throw NSError(domain: "Veo", code: 500, userInfo: [NSLocalizedDescriptionKey: err])
        }

        let pollURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/\(operationName)?key=\(apiKey)")!
        for attempt in 1...36 {
            await onStatus("Рендеринг видео Veo (\(attempt * 5) сек)...")
            try await Task.sleep(nanoseconds: 5_000_000_000)

            let (pollData, _) = try await URLSession.shared.data(from: pollURL)
            guard let pollJson = try JSONSerialization.jsonObject(with: pollData) as? [String: Any] else { continue }

            if let done = pollJson["done"] as? Bool, done {
                if let errorObj = pollJson["error"] as? [String: Any],
                   let msg = errorObj["message"] as? String {
                    throw NSError(domain: "Veo", code: 500, userInfo: [NSLocalizedDescriptionKey: msg])
                }

                if let responseObj = pollJson["response"] as? [String: Any],
                   let genResp = responseObj["generateVideoResponse"] as? [String: Any],
                   let samples = genResp["generatedSamples"] as? [[String: Any]],
                   let videoObj = samples.first?["video"] as? [String: Any],
                   let uriString = videoObj["uri"] as? String,
                   let downloadURL = URL(string: "\(uriString)&key=\(apiKey)") {
                    await onStatus("Скачивание готового MP4...")
                    let (videoData, _) = try await URLSession.shared.data(from: downloadURL)
                    let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("veo_\(UUID().uuidString).mp4")
                    try videoData.write(to: tempURL)
                    return tempURL
                }
                throw NSError(domain: "Veo", code: 502, userInfo: [NSLocalizedDescriptionKey: "Видео сгенерировано, но ссылка не найдена."])
            }
        }

        throw NSError(domain: "Veo", code: 408, userInfo: [NSLocalizedDescriptionKey: "Превышено время ожидания генерации видео."])
    }
}
