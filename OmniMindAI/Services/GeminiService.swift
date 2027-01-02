import Foundation
import UIKit

struct GeminiAvailableModels {
    let textModels: [String]
    let imageModels: [String]
    let videoModels: [String]
}

struct GeminiToolFileRequest: Hashable {
    let format: ExportFileFormat
    let title: String
    let markdownContent: String
    let chatReply: String?
}

struct GeminiChatResponse {
    let text: String
    let fileRequests: [GeminiToolFileRequest]
}

final class GeminiService {
    static let shared = GeminiService()
    private init() {}
    
    private let baseURL = "https://generativelanguage.googleapis.com/v1beta"
    
    private func googleRequest(_ url:URL, apiKey:String) throws -> URLRequest {
        guard url.scheme == "https", url.host == "generativelanguage.googleapis.com",
              url.port == nil || url.port == 443, url.user == nil, url.password == nil else { throw URLError(.badURL) }
        var request = URLRequest(url:url)
        request.setValue(apiKey, forHTTPHeaderField:"x-goog-api-key")
        return request
    }

    // MARK: - 1. Загрузка живого списка моделей (ListModels)
    func fetchAvailableModels(apiKey: String) async throws -> GeminiAvailableModels {
        guard !apiKey.isEmpty else {
            throw NSError(domain: "GeminiService", code: 401, userInfo: [NSLocalizedDescriptionKey: "Не указан Gemini API Key"])
        }
        
        var modelsArray: [[String: Any]] = []
        var pageToken: String? = nil
        var seenTokens = Set<String>()
        repeat {
            guard var components = URLComponents(string: "\(baseURL)/models") else { throw URLError(.badURL) }
            var items = [URLQueryItem(name: "pageSize", value: "100")]
            if let pageToken { items.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            components.queryItems = items
            guard let url = components.url else { throw URLError(.badURL) }
            var request = try googleRequest(url,apiKey:apiKey)
            request.timeoutInterval = 30
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw NSError(domain: "HTTP", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Google API: HTTP \(http.statusCode)"])
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw URLError(.cannotParseResponse)
            }
            modelsArray.append(contentsOf: json["models"] as? [[String: Any]] ?? [])
            pageToken = json["nextPageToken"] as? String
            if let token = pageToken, !seenTokens.insert(token).inserted { throw URLError(.cannotParseResponse) }
        } while pageToken?.isEmpty == false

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
            } else if ModelCatalogPolicy.googleChat(cleanName, methods: methods) {
                textModels.append(cleanName)
            }
        }
        
        return GeminiAvailableModels(
            textModels: Set(textModels).sorted(by: >),
            imageModels: Set(imageModels).sorted(by: >),
            videoModels: Set(videoModels).sorted(by: >)
        )
    }
    
    // MARK: - 2. Генерация ответа с Function Calling (create_office_file)
    func generateChatResponseWithTools(
        messages: [ChatMessage],
        model: String,
        apiKey: String,
        userProfile: String,
        searchContext: String? = nil,
        extraSystemPrompt: String? = nil,
        enableFileTool: Bool = true,
        forceFileTool: Bool = false,
        onUpdate: (@MainActor (String) -> Void)? = nil,
        agentTurn: OmniTurn? = nil, nativeAllowed: Bool = true, retryTrace: APIRequestTrace? = nil
    ) async throws -> GeminiChatResponse {
        guard !apiKey.isEmpty else {
            throw NSError(domain: "GeminiService", code: 401, userInfo: [NSLocalizedDescriptionKey: "Добавьте Gemini API Key во вкладке Настройки."])
        }
        
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "models/", with: "")
        guard let url = URL(string: "\(baseURL)/models/\(cleanModel):generateContent") else {
            throw URLError(.badURL)
        }
        
        let trace = retryTrace ?? APIRequestTrace(provider: "Google", purpose: "Чат / инструменты", model: cleanModel)
        defer { if retryTrace == nil { trace.finish() } }
        var systemParts: [String] = [AssistantContext.instruction(model: cleanModel, mode: "Облачный / Gemini")]
        let trimmedProfile = userProfile.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedProfile.isEmpty {
            systemParts.append("Постоянная информация о пользователе (учитывай это в ответах):\n\(trimmedProfile)")
        }
        if enableFileTool {
            systemParts.append("""
            У тебя есть встроенный инструмент create_office_file для создания настоящих файлов Word (.docx), Excel (.xlsx), PowerPoint (.pptx) и PDF (.pdf) прямо на iPhone пользователя.
            НИКОГДА не говори пользователю, что ты не умеешь создавать файлы, .docx, .xlsx, .pdf или кнопки скачивания.
            Когда пользователь просит создать, оформить, выгрузить или сохранить документ/таблицу/отчёт в формате Word, Excel, PowerPoint или PDF — обязательно вызови инструмент create_office_file и передай туда полное структурированное содержимое в Markdown.
            """)
        }
        if let extra = extraSystemPrompt, !extra.isEmpty {
            systemParts.append(extra)
        }
        
        let contents = buildContents(from: messages, searchContext: searchContext)
        
        let native = agentTurn != nil && nativeAllowed && !enableFileTool
        if let agentTurn { systemParts.append(agentTurn.instruction(native:native)) }
        var payloadWithTools = buildRequestBody(
            contents: contents,
            systemParts: systemParts,
            includeFileTool: enableFileTool,
            forceFileTool: forceFileTool
        )
        
        if native, let agentTurn {
            payloadWithTools["tools"] = [["functionDeclarations":[agentTurn.tools.declaration]]]
        }
        if !enableFileTool, onUpdate != nil || agentTurn != nil {
            let update: @MainActor (String) -> Void = onUpdate ?? { _ in }
            guard let streamURL = URL(string: url.absoluteString.replacingOccurrences(of: ":generateContent", with: ":streamGenerateContent?alt=sse")) else { throw URLError(.badURL) }
            do {
                let result = try await streamText(url:streamURL,apiKey:apiKey,body:payloadWithTools,trace:trace,onUpdate:update,agent:agentTurn != nil)
                trace.success(); return result
            } catch {
                let failure = error as NSError
                guard native, failure.domain == "HTTP", failure.code == 400 else { throw error }
                try Task.checkCancellation()
                return try await generateChatResponseWithTools(messages:messages,model:model,apiKey:apiKey,
                    userProfile:userProfile,searchContext:searchContext,extraSystemPrompt:extraSystemPrompt,
                    enableFileTool:false,onUpdate:onUpdate,agentTurn:agentTurn,nativeAllowed:false,retryTrace:trace)
            }
        }
        do {
            let data = try await sendGenerateRequest(url: url, apiKey:apiKey, body: payloadWithTools)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { trace.read(json) }
            let result = try parseGenerateResponse(data: data)
            trace.success(); return result
        } catch {
            // Запасной вариант: если конкретная экспериментальная модель не поддерживает tools (HTTP 400) — повторяем без tools
            let nsErr = error as NSError
            if enableFileTool && nsErr.code == 400 {
                let fallbackBody = buildRequestBody(
                    contents: contents,
                    systemParts: systemParts,
                    includeFileTool: false,
                    forceFileTool: false
                )
                let data = try await sendGenerateRequest(url: url, apiKey:apiKey, body: fallbackBody)
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { trace.read(json) }
                let result = try parseGenerateResponse(data: data)
                trace.success(); return result
            }
            throw error
        }
    }
    
    // Обратно совместимая обёртка для простых вызовов (Консилиум и т. д.)
    func generateChatResponse(
        messages: [ChatMessage],
        model: String,
        apiKey: String,
        userProfile: String,
        searchContext: String? = nil,
        extraSystemPrompt: String? = nil,
        onUpdate: (@MainActor (String) -> Void)? = nil,
        agentTurn: OmniTurn? = nil
    ) async throws -> String {
        let result = try await generateChatResponseWithTools(
            messages: messages,
            model: model,
            apiKey: apiKey,
            userProfile: userProfile,
            searchContext: searchContext,
            extraSystemPrompt: extraSystemPrompt,
            enableFileTool: false,
            forceFileTool: false,
            onUpdate: onUpdate, agentTurn: agentTurn
        )
        return result.text
    }
    
    private func streamText(url: URL, apiKey: String, body: [String: Any], trace: APIRequestTrace, onUpdate: @MainActor (String) -> Void, agent: Bool = false) async throws -> GeminiChatResponse {
        var request = try googleRequest(url,apiKey:apiKey)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 90
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("identity", forHTTPHeaderField:"Accept-Encoding")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        trace.responseHeaders()
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200...299).contains(http.statusCode) else {
            throw NSError(domain: "HTTP", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "Gemini HTTP \(http.statusCode)"])
        }
        var text = ""
        var calls = OmniCalls()
        var finish: String?
        var lastUpdate = Date.distantPast
        do {
            for try await line in bytes.lines {
                trace.receivedLine()
            try Task.checkCancellation()
            guard let payload = StreamPayload.data(from: line), !payload.isEmpty else { continue }
            guard let object = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else { continue }
            trace.read(object)
            if let error = object["error"] as? [String: Any] {
                throw NSError(domain: "Gemini", code: 502, userInfo: [NSLocalizedDescriptionKey: error["message"] as? String ?? "Streaming error"])
            }
            if let candidate = (object["candidates"] as? [[String: Any]])?.first, let reason = candidate["finishReason"] as? String { finish = reason }
            if agent { calls.google(object) }
            let delta = StreamPayload.geminiText(object)
            if !delta.isEmpty { text += delta }
                if Date().timeIntervalSince(lastUpdate) >= 0.035 {
                    let display = text.isEmpty ? (calls.preview ?? "") : text
                    if !display.isEmpty {
                        trace.textUpdate()
                        await onUpdate(display)
                        lastUpdate = Date()
                    }
                }
        }
        } catch {
            if !text.isEmpty { await onUpdate(text) }
            throw error
        }
        try Task.checkCancellation()
        if agent { text = calls.finish(text,complete:finish == "STOP") }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NSError(domain: "Gemini", code: 502, userInfo: [NSLocalizedDescriptionKey: "Модель не вернула текст (\(finish ?? "empty stream"))"])
        }
        if !agent && finish == "MAX_TOKENS" { text += "\n\n⚠️ Ответ достиг лимита генерации." }
        if !agent && finish == nil { text += "\n\n⚠️ Поток завершился без подтверждения окончания ответа." }
        await onUpdate(text)
        return GeminiChatResponse(text: text, fileRequests: [])
    }

    private func buildContents(from messages: [ChatMessage], searchContext: String?) -> [[String: Any]] {
        var contents: [[String: Any]] = []
        let validMessages = messages.filter { $0.role != .system }
        
        for (index, msg) in validMessages.enumerated() {
            let apiRole = (msg.role == .user) ? "user" : "model"
            var parts: [[String: Any]] = []
            
            if let attachments = msg.attachments {
                for attachment in attachments where attachment.mimeType != "application/zip" {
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
            if index == validMessages.count - 1, msg.role == .user, let searchContext = searchContext, !searchContext.isEmpty {
                messageText += "\n\n[Актуальные данные из интернета (Tavily Search)]:\n\(searchContext)\n\nИспользуй эти свежие данные только если они напрямую относятся к запросу пользователя. Если они нерелевантны — полностью игнорируй их."
            }
            
            if !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                parts.append(["text": messageText])
            }
            
            if !parts.isEmpty {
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
        return contents
    }
    
    private func buildRequestBody(
        contents: [[String: Any]],
        systemParts: [String],
        includeFileTool: Bool,
        forceFileTool: Bool
    ) -> [String: Any] {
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
        
        if includeFileTool {
            let createOfficeFileDecl: [String: Any] = [
                "name": "create_office_file",
                "description": "Создаёт реальный офисный файл (.docx, .xlsx, .pptx или .pdf) на iPhone пользователя и прикрепляет карточку скачивания прямо в чат.",
                "parameters": [
                    "type": "OBJECT",
                    "properties": [
                        "format": [
                            "type": "STRING",
                            "enum": ["docx", "xlsx", "pdf", "pptx"],
                            "description": "Формат файла: docx (Word), xlsx (Excel), pptx (PowerPoint) или pdf (PDF)."
                        ],
                        "title": [
                            "type": "STRING",
                            "description": "Короткое понятное название документа (2–5 слов, без расширения)."
                        ],
                        "markdown_content": [
                            "type": "STRING",
                            "description": "Полное содержимое файла в Markdown: заголовки #, ##, списки, а для Excel/таблиц — чёткие Markdown-таблицы."
                        ],
                        "chat_reply": [
                            "type": "STRING",
                            "description": "Краткое дружелюбное сообщение пользователю в чат о том, что файл готов и что в нём находится."
                        ]
                    ],
                    "required": ["format", "title", "markdown_content", "chat_reply"]
                ]
            ]
            
            body["tools"] = [
                ["functionDeclarations": [createOfficeFileDecl]]
            ]
            
            if forceFileTool {
                body["toolConfig"] = [
                    "functionCallingConfig": [
                        "mode": "ANY",
                        "allowedFunctionNames": ["create_office_file"]
                    ]
                ]
            } else {
                body["toolConfig"] = [
                    "functionCallingConfig": [
                        "mode": "AUTO"
                    ]
                ]
            }
        }
        
        return body
    }
    
    private func sendGenerateRequest(url: URL, apiKey:String, body: [String: Any]) async throws -> Data {
        var request = try googleRequest(url,apiKey:apiKey)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 90
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            let errorText = String(data: data, encoding: .utf8) ?? "Ошибка HTTP \(httpResponse.statusCode)"
            throw NSError(domain: "HTTP", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: errorText])
        }
        return data
    }
    
    private func parseGenerateResponse(data: Data) throws -> GeminiChatResponse {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let firstCandidate = candidates.first,
              let content = firstCandidate["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            let raw = String(data: data, encoding: .utf8) ?? "Пустой ответ от сервера"
            throw NSError(domain: "GeminiService", code: 500, userInfo: [NSLocalizedDescriptionKey: raw])
        }
        
        var textChunks: [String] = []
        var fileRequests: [GeminiToolFileRequest] = []
        
        for part in parts {
            if (part["thought"] as? Bool) != true, let t = part["text"] as? String, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                textChunks.append(t)
            }
            if let fnCall = part["functionCall"] as? [String: Any],
               let name = fnCall["name"] as? String,
               name == "create_office_file",
               let args = fnCall["args"] as? [String: Any] {
                let rawFmt = (args["format"] as? String ?? "docx").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                let format = ExportFileFormat(rawValue: rawFmt) ?? .docx
                let title = (args["title"] as? String ?? "Документ").trimmingCharacters(in: .whitespacesAndNewlines)
                let md = (args["markdown_content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let chatReply = (args["chat_reply"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                if !md.isEmpty {
                    fileRequests.append(GeminiToolFileRequest(
                        format: format,
                        title: title.isEmpty ? "OmniMind Документ" : title,
                        markdownContent: md,
                        chatReply: chatReply
                    ))
                }
            }
        }
        
        var combinedText = textChunks.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if combinedText.isEmpty, let firstFile = fileRequests.first {
            if let customReply = firstFile.chatReply, !customReply.isEmpty {
                combinedText = customReply
            } else {
                combinedText = "Готово! Файл «\(firstFile.title)» (\(firstFile.format.shortBadge)) создан и доступен для скачивания ниже."
            }
        }
        
        return GeminiChatResponse(
            text: combinedText.isEmpty ? "Модель вернула пустой ответ." : combinedText,
            fileRequests: fileRequests
        )
    }
    
    // MARK: - 3. Генерация изображений (Imagen :predict + Gemini Image :generateContent)
    func generateImage(prompt: String, aspectRatio: String, model: String, apiKey: String) async throws -> UIImage {
        guard !apiKey.isEmpty else {
            throw NSError(domain: "GeminiService", code: 401, userInfo: [NSLocalizedDescriptionKey: "Добавьте Gemini API Key во вкладке Настройки."])
        }
        
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "models/", with: "")
        
        let trace = APIRequestTrace(provider: "Google", purpose: "Изображение", model: cleanModel)
        defer { trace.finish() }
        if cleanModel.lowercased().contains("gemini") {
            guard let url = URL(string: "\(baseURL)/models/\(cleanModel):generateContent") else {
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
            
            var request = try googleRequest(url,apiKey:apiKey)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.timeoutInterval = 90
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            
            let (data, response) = try await URLSession.shared.data(for: request)
            if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
                let errorText = String(data: data, encoding: .utf8) ?? "Ошибка HTTP \(httpResponse.statusCode)"
                throw NSError(domain: "HTTP", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: errorText])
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
                        trace.success(); return image
                    }
                }
            }
            let raw = String(data: data, encoding: .utf8) ?? "Не удалось извлечь изображение"
            throw NSError(domain: "GeminiService", code: 500, userInfo: [NSLocalizedDescriptionKey: raw])
        }
        
        guard let url = URL(string: "\(baseURL)/models/\(cleanModel):predict") else {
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
        
        var request = try googleRequest(url,apiKey:apiKey)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 90
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            let errorText = String(data: data, encoding: .utf8) ?? "Ошибка HTTP \(httpResponse.statusCode)"
            throw NSError(domain: "HTTP", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: errorText])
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
        
        trace.success(); return image
    }
    
    // MARK: - 4. Генерация видео (Veo)
    func generateVideo(prompt: String, aspectRatio: String, model: String, apiKey: String, resolution: String? = nil) async throws -> URL {
        guard MediaGenerationPolicy.videoEnabled else { throw NSError(domain: "Media", code: 400, userInfo: [NSLocalizedDescriptionKey: "Генерация видео отключена."]) }
        let requested = MediaGenerationPolicy.requestedRatio(prompt) ?? aspectRatio
        guard !apiKey.isEmpty else {
            throw NSError(domain: "GeminiService", code: 401, userInfo: [NSLocalizedDescriptionKey: "Добавьте Gemini API Key во вкладке Настройки."])
        }
        
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "models/", with: "")
        guard let url = URL(string: "\(baseURL)/models/\(cleanModel):predictLongRunning") else {
            throw URLError(.badURL)
        }
        
        var parameters = ["aspectRatio": requested]
        if let size = MediaGenerationPolicy.requestedVideoResolution(prompt, model: model) ?? resolution {
            parameters["resolution"] = size.lowercased()
        }
        let body: [String: Any] = ["instances": [["prompt": prompt]], "parameters": parameters]

        var request = try googleRequest(url,apiKey:apiKey)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await URLSession.shared.data(for: request)
        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            let errorText = String(data: data, encoding: .utf8) ?? "Ошибка HTTP \(httpResponse.statusCode)"
            throw NSError(domain: "HTTP", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: errorText])
        }
        
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let operationName = json["name"] as? String else {
            let raw = String(data: data, encoding: .utf8) ?? "Не получено имя операции Veo"
            throw NSError(domain: "GeminiService", code: 500, userInfo: [NSLocalizedDescriptionKey: raw])
        }
        
        for _ in 0..<36 {
            try await Task.sleep(nanoseconds: 5_000_000_000)
            guard let pollURL = URL(string: "\(baseURL)/\(operationName)") else { continue }
            let poll = try googleRequest(pollURL,apiKey:apiKey)
            let (pollData, _) = try await URLSession.shared.data(for:poll)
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
                        if let downloadURL = URL(string:uri) {
                            let download = try googleRequest(downloadURL,apiKey:apiKey)
                            let (videoBytes, response) = try await URLSession.shared.data(for:download)
                            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                                throw URLError(.badServerResponse)
                            }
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
