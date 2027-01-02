import Foundation
import Security
import AuthenticationServices
import CryptoKit
import UIKit

final class KeychainService {
    static let shared = KeychainService()
    private init() {}
    
    enum KeyName: String {
        case cloudSession = "com.omnimind.cloudSession"
        case cloudVerifier = "com.omnimind.cloudVerifier"
        case cloudPendingRecovery = "com.omnimind.cloudPendingRecovery"
        case cloudRecovery = "com.omnimind.cloudRecovery"
        case anyModelAPIKey = "com.omnimind.anyModelApiKey"
        case geminiAPIKey = "com.omnimind.geminiApiKey"
        case tavilyAPIKey = "com.omnimind.tavilyApiKey"
        case openRouterAPIKey = "com.omnimind.openRouterApiKey"
    }
    
    @discardableResult
    func save(_ value: String, for key: KeyName) -> Bool {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key.rawValue
        ]
        guard !value.isEmpty else { return delete(for:key) }
        if read(for: key) == value { return true }
        let attributes = [kSecValueData as String:data] as CFDictionary
        var status = SecItemUpdate(query as CFDictionary,attributes)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(addQuery as CFDictionary,nil)
            if status == errSecDuplicateItem { status = SecItemUpdate(query as CFDictionary,attributes) }
        }
        return status == errSecSuccess && read(for:key) == value
    }

    func read(for key: KeyName) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key.rawValue,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return nil
        }
        return string
    }
    
    @discardableResult
    func delete(for key: KeyName) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key.rawValue
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

// MARK: - OpenRouter Service (OAuth PKCE, проверка /key и Мульти-Консилиум)
@MainActor
final class OpenRouterService: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = OpenRouterService()
    private override init() { super.init() }
    
    private var authSession: ASWebAuthenticationSession?
    
    static let defaultFreeModels: [String] = [
        "openrouter/free",
        "google/gemma-3-27b-it:free",
        "meta-llama/llama-3.3-70b-instruct:free",
        "deepseek/deepseek-r1:free"
    ]
    
    static let defaultProModels: [String] = [
        "google/gemini-2.5-pro",
        "openai/gpt-4o",
        "anthropic/claude-3.7-sonnet"
    ]
    
    private struct KeyInfoEnvelope: Decodable {
        struct Payload: Decodable {
            let label: String?
            let usage: Double?
            let limit: Double?
            let limit_remaining: Double?
            let is_free_tier: Bool?
        }
        let data: Payload
    }
    
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes
        let windowScene = scenes.first { $0.activationState == .foregroundActive } as? UIWindowScene
            ?? scenes.first as? UIWindowScene
        return windowScene?.windows.first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
    
    // MARK: - Проверка валидности ключа и остатка лимитов (GET /api/v1/key)
    func verifyAPIKey(_ apiKey: String) async throws -> OpenRouterKeyInfo {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "OpenRouter", code: 401, userInfo: [
                NSLocalizedDescriptionKey: "API-ключ OpenRouter не указан."
            ])
        }
        
        let url = URL(string: "https://openrouter.ai/api/v1/key")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(trimmed)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("OmniMind AI iOS", forHTTPHeaderField: "X-Title")
        request.timeoutInterval = 15
        
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "OpenRouter", code: 500, userInfo: [
                NSLocalizedDescriptionKey: "Нет ответа от сервера OpenRouter."
            ])
        }
        
        if http.statusCode == 401 || http.statusCode == 403 {
            throw NSError(domain: "HTTP", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "Ключ OpenRouter недействителен или отозван (HTTP \(http.statusCode)). Проверь ключ или войди заново."
            ])
        }
        
        guard (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? "Ошибка OpenRouter (HTTP \(http.statusCode))"
            throw NSError(domain: "HTTP", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: errText])
        }
        
        let decoded = try JSONDecoder().decode(KeyInfoEnvelope.self, from: data)
        return OpenRouterKeyInfo(
            label: decoded.data.label,
            usage: decoded.data.usage ?? 0.0,
            limit: decoded.data.limit,
            limitRemaining: decoded.data.limit_remaining,
            isFreeTier: decoded.data.is_free_tier ?? false,
            checkedAt: Date()
        )
    }
    
    // MARK: - OAuth PKCE Авторизация в 1 клик
    func authenticateWithPKCE() async throws -> String {
        let verifier = generateCodeVerifier()
        let challenge = generateCodeChallenge(from: verifier)
        let callbackScheme = "omnimind"
        let callbackURL = "\(callbackScheme)://openrouter-callback"
        
        var components = URLComponents(string: "https://openrouter.ai/auth")!
        components.queryItems = [
            URLQueryItem(name: "callback_url", value: callbackURL),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]
        
        guard let authURL = components.url else {
            throw NSError(domain: "OpenRouter", code: -1, userInfo: [NSLocalizedDescriptionKey: "Не удалось сформировать ссылку авторизации."])
        }
        
        let authCode: String = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: callbackScheme
            ) { returnedURL, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let url = returnedURL,
                      let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                      let code = items.first(where: { $0.name == "code" })?.value,
                      !code.isEmpty else {
                    continuation.resume(throwing: NSError(
                        domain: "OpenRouter",
                        code: -2,
                        userInfo: [NSLocalizedDescriptionKey: "OpenRouter не вернул код авторизации."]
                    ))
                    return
                }
                continuation.resume(returning: code)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.authSession = session
            session.start()
        }
        
        let exchangeURL = URL(string: "https://openrouter.ai/api/v1/auth/keys")!
        var req = URLRequest(url: exchangeURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 20
        
        let payload: [String: String] = [
            "code": authCode,
            "code_verifier": verifier,
            "code_challenge_method": "S256"
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)
        
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let apiKey = json["key"] as? String, !apiKey.isEmpty else {
            let errText = String(data: data, encoding: .utf8) ?? "Ошибка обмена ключа OpenRouter"
            throw NSError(domain: "OpenRouter", code: -3, userInfo: [NSLocalizedDescriptionKey: errText])
        }
        
        return apiKey
    }
    
    private func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    
    private func generateCodeChallenge(from verifier: String) -> String {
        let data = Data(verifier.utf8)
        let hash = SHA256.hash(data: data)
        return Data(hash).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    
    // MARK: - Загрузка актуального списка моделей OpenRouter (бесплатные :free сверху)
    // No UI state is used here. JSON decoding and capability filtering run on
    // the generic executor instead of the service's MainActor.
    nonisolated func fetchAvailableModels() async throws -> [String] {
        var request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/models")!)
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["data"] as? [[String: Any]] else {
            throw NSError(domain: "OpenRouter", code: 500, userInfo: [NSLocalizedDescriptionKey: "Не удалось загрузить каталог моделей OpenRouter."])
        }
        
        let ids = ModelCatalogPolicy.routerIDs(list)
        RouterPricingRegistry.shared.replace(list)
        guard !ids.isEmpty else { throw URLError(.cannotParseResponse) }
        return ids

    }
    
    // MARK: - Генерация ответа через OpenRouter (Chat Completions API)
    func generateChatResponse(
        messages: [ChatMessage],
        model: String,
        apiKey: String,
        userProfile: String,
        extraSystemPrompt: String? = nil,
        onUpdate: (@MainActor (String) -> Void)? = nil,
        mode: String = "Консилиум / OpenRouter",
        onModel: (@MainActor (String) -> Void)? = nil,
        purpose: String = "Чат", agentTurn: OmniTurn? = nil, nativeAllowed: Bool = true, retryTrace: APIRequestTrace? = nil
    ) async throws -> String {
        guard !apiKey.isEmpty else {
            throw NSError(domain: "OpenRouter", code: 401, userInfo: [NSLocalizedDescriptionKey: "Не задан OpenRouter API Key."])
        }
        
        let trace = retryTrace ?? APIRequestTrace(provider: "OpenRouter", purpose: purpose, model: model)
        defer { if retryTrace == nil { trace.finish() } }
        let url = URL(string: "https://openrouter.ai/api/v1/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("OmniMind AI iOS", forHTTPHeaderField: "X-Title")
        request.timeoutInterval = 45
        
        let native = agentTurn != nil && nativeAllowed && RouterPricingRegistry.shared.supportsTools(model)
        var calls = OmniCalls()
        var systemPrompt = AssistantContext.instruction(model: model, mode: mode)
        if let agentTurn { systemPrompt += agentTurn.instruction(native:native) }
        let trimmedProfile = userProfile.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedProfile.isEmpty {
            systemPrompt += "\nИнформация о пользователе: \(trimmedProfile)"
        }
        if let extra = extraSystemPrompt, !extra.isEmpty {
            systemPrompt += "\n\(extra)"
        }
        
        var apiMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt]
        ]
        
        let supportsImages = RouterPricingRegistry.shared.vision(model)
        for msg in messages.suffix(10) where msg.role != .system {
            let role = msg.role == .user ? "user" : "assistant"
            var parts: [[String: Any]] = [["type": "text", "text": msg.content]]
            for attachment in msg.attachments ?? [] {
                if attachment.isImage {
                    if msg.id != messages.last?.id && supportsImages != true { continue }
                    guard let data = attachment.base64Data else { throw DocumentInput.problem("Не удалось прочитать изображение.") }
                    parts.append(["type": "image_url", "image_url": ["url": "data:\(attachment.mimeType);base64,\(data)"]])
                } else if let text = attachment.textContent {
                    parts.append(["type": "text", "text": "\(attachment.fileName):\n\(text)"])
                } else if attachment.isPDF {
                    if msg.id == messages.last?.id { throw DocumentInput.problem("Не удалось прочитать PDF. Прикрепите файл повторно.") }
                    parts.append(["type":"text", "text":"[Текст старого PDF недоступен]"])
                }
            }
            apiMessages.append(["role": role, "content": parts.count == 1 ? msg.content as Any : parts as Any])
        }
        
        var body: [String: Any] = [
            "model": model,
            "messages": apiMessages,
            "stream": onUpdate != nil, "usage": ["include": true]
        ]
        if native, let agentTurn { body["tools"] = [agentTurn.tools.chatTool] }
        if AnyModelCatalog.isFreeRouter(model) {
            body["provider"] = ["max_price": ["prompt": 0, "completion": 0, "request": 0, "image": 0]]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        if let onUpdate {
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
            request.setValue("identity", forHTTPHeaderField:"Accept-Encoding")
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        trace.responseHeaders()
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if native, [400,404,422].contains(http.statusCode) {
                try Task.checkCancellation()
                return try await generateChatResponse(messages:messages,model:model,apiKey:apiKey,userProfile:userProfile,
                    extraSystemPrompt:extraSystemPrompt,onUpdate:onUpdate,mode:mode,onModel:onModel,purpose:purpose,
                    agentTurn:agentTurn,nativeAllowed:false,retryTrace:trace)
            }
            guard (200...299).contains(http.statusCode) else {
                throw NSError(domain: "HTTP", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "OpenRouter HTTP \(http.statusCode)"])
            }
            var text = ""
            var finished = false, validEnd = true
            var lastUpdate = Date.distantPast
            do {
                for try await line in bytes.lines {
                trace.receivedLine()
                try Task.checkCancellation()
                guard let payload = StreamPayload.data(from: line), !payload.isEmpty else { continue }
                if payload == "[DONE]" { finished = true; break }
                guard let obj = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else { continue }
                if let error = obj["error"] as? [String: Any] {
                    let code = error["code"] as? Int ?? Int(error["code"] as? String ?? "") ?? 502
                    throw NSError(domain: "HTTP", code: code, userInfo: [NSLocalizedDescriptionKey: "OpenRouter stream HTTP \(code)"])
                }
                if let actual = trace.read(obj) { onModel?(actual) }
                if native { calls.ingest(obj) }
                if let choice = (obj["choices"] as? [[String: Any]])?.first, let reason = choice["finish_reason"] as? String {
                    finished = true
                    validEnd = validEnd && ["stop","tool_calls"].contains(reason)
                    if reason == "length" { text += "\n\n⚠️ Ответ достиг лимита генерации." }
                    if reason == "error" { throw URLError(.cannotParseResponse) }
                }
                let delta = StreamPayload.routerText(obj)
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
            if agentTurn != nil { text = calls.finish(text,complete:finished && validEnd) }
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw URLError(.zeroByteResource) }
            if !finished && agentTurn == nil { text += "\n\n⚠️ Поток завершился без подтверждения окончания ответа." }
            await onUpdate(text)
            if finished { trace.success() }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "OpenRouter", code: 500, userInfo: [NSLocalizedDescriptionKey: "Нет ответа от OpenRouter."])
        }
        
        if !(200...299).contains(http.statusCode) {
            if native, [400,404,422].contains(http.statusCode) {
                try Task.checkCancellation()
                return try await generateChatResponse(messages:messages,model:model,apiKey:apiKey,userProfile:userProfile,
                    extraSystemPrompt:extraSystemPrompt,onUpdate:onUpdate,mode:mode,onModel:onModel,purpose:purpose,
                    agentTurn:agentTurn,nativeAllowed:false,retryTrace:trace)
            }
            if http.statusCode == 402 {
                throw NSError(domain: "HTTP", code: 402, userInfo: [NSLocalizedDescriptionKey: "Недостаточно средств на балансе OpenRouter для модели \(model). Выбери бесплатную модель с суффиксом :free в Настройках."])
            }
            let errText = String(data: data, encoding: .utf8) ?? "Ошибка OpenRouter (\(http.statusCode))"
            throw NSError(domain: "HTTP", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: errText])
        }
        
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw NSError(domain: "OpenRouter", code: 500, userInfo: [NSLocalizedDescriptionKey: "Некорректный формат ответа OpenRouter."])
        }
        
        var content = message["content"] as? String ?? ""
        if agentTurn != nil {
            if native { calls.ingest(json) }
            let reason = first["finish_reason"] as? String
            content = calls.finish(content,complete:reason == nil || reason == "stop" || reason == "tool_calls")
        }
        guard !content.isEmpty else { throw URLError(.zeroByteResource) }
        trace.read(json); trace.success()
        if let actual = json["model"] as? String, !actual.isEmpty { onModel?(actual) }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
