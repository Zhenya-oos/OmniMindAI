import Foundation
import SwiftUI
import AuthenticationServices
import CryptoKit
import UIKit

struct CloudUser: Codable { let id: UUID; let email: String? }
struct CloudSession: Codable {
    let access_token: String
    let refresh_token: String
    let expires_in: Int?
    let user: CloudUser
    var expiration: Date?
}
struct CloudFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
final class CloudAccountService: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let base = "https://ohoyiexwzyritlfkrvbr.supabase.co"
    static let publicKey = "sb_publishable_sdLVP8aqyzfVFPwWufUwJg_T6S5HnLJ"
    static let redirect = "omnimindai://auth/callback"
    @Published private(set) var session: CloudSession?
    @Published var recoveryRequired = false
    private var browser: ASWebAuthenticationSession?
    private var refresh: (id:UUID, session:UUID, task:Task<String,Error>)?
    private var sessionVersion = UUID()
    override init() {
        super.init()
        if let text = KeychainService.shared.read(for: .cloudSession), let data = text.data(using: .utf8) {
            session = try? JSONDecoder().decode(CloudSession.self, from: data)
        }
        recoveryRequired = KeychainService.shared.read(for: .cloudRecovery) == "1"
    }
    private func persist(_ value: CloudSession) throws {
        var updated = value
        updated.expiration = Date().addingTimeInterval(Double(value.expires_in ?? 3600))
        let data = try JSONEncoder().encode(updated)
        guard let text = String(data: data, encoding: .utf8) else { throw CloudFailure(message: "Ошибка сохранения сессии") }
        KeychainService.shared.save(text, for: .cloudSession)
        guard KeychainService.shared.read(for: .cloudSession) == text else { throw CloudFailure(message: "iOS не разрешила сохранить сессию в Keychain. Проверьте подпись приложения.") }
        sessionVersion = UUID()
        session = updated
    }
    func request(_ path: String, method: String = "POST", body: Data? = nil, token: String? = nil, contentType: String = "application/json", timeout: TimeInterval = 35) async throws -> Data {
        guard let url = URL(string: Self.base + path) else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue(Self.publicKey, forHTTPHeaderField: "apikey")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard (200...299).contains(http.statusCode) else {
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let message = object?["msg"] as? String ?? object?["message"] as? String ?? object?["error_description"] as? String ?? "HTTP \(http.statusCode)"
            throw CloudFailure(message: String(message.prefix(300)))
        }
        return data
    }
    private func json(_ values: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: values) }
    private func accept(_ data: Data) throws { try persist(JSONDecoder().decode(CloudSession.self, from: data)) }
    func signIn(email: String, password: String) async throws {
        try accept(await request("/auth/v1/token?grant_type=password", body: json(["email": email, "password": password])))
    }
    private func challenge() throws -> String {
        let verifier = UUID().uuidString.replacingOccurrences(of: "-", with: "") + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        guard KeychainService.shared.save(verifier, for: .cloudVerifier) else {
            throw CloudFailure(message:"Не удалось сохранить данные входа в Keychain.")
        }
        return Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    private var emailRedirect: String { Self.redirect.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? Self.redirect }
    func signUp(email: String, password: String) async throws -> Bool {
        let c = try challenge()
        KeychainService.shared.delete(for: .cloudPendingRecovery)
        let data = try await request("/auth/v1/signup?redirect_to=\(emailRedirect)", body: json(["email": email, "password": password, "code_challenge": c, "code_challenge_method": "s256"]))
        if let value = try? JSONDecoder().decode(CloudSession.self, from: data) { try persist(value); return true }
        return false
    }
    func sendRecovery(email: String) async throws {
        let c = try challenge()
        guard KeychainService.shared.save("1", for: .cloudPendingRecovery) else {
            throw CloudFailure(message:"Не удалось сохранить запрос восстановления в Keychain.")
        }
        _ = try await request("/auth/v1/recover?redirect_to=\(emailRedirect)", body: json(["email": email, "code_challenge": c, "code_challenge_method": "s256"]))
    }
    func changePassword(_ password: String) async throws {
        let token = try await accessToken()
        _ = try await request("/auth/v1/user", method: "PUT", body: json(["password": password]), token: token)
        recoveryRequired = false
        KeychainService.shared.delete(for: .cloudRecovery)
    }
    func google() async throws {
        let c = try challenge()
        KeychainService.shared.delete(for: .cloudPendingRecovery)
        var components = URLComponents(string: Self.base + "/auth/v1/authorize")!
        components.queryItems = [URLQueryItem(name: "provider", value: "google"), URLQueryItem(name: "redirect_to", value: Self.redirect), URLQueryItem(name: "code_challenge", value: c), URLQueryItem(name: "code_challenge_method", value: "s256")]
        guard let url = components.url else { throw URLError(.badURL) }
        let callback: URL = try await withCheckedThrowingContinuation { continuation in
            let web = ASWebAuthenticationSession(url: url, callbackURLScheme: "omnimindai") { result, error in
                if let result { continuation.resume(returning: result) }
                else { continuation.resume(throwing: error ?? CloudFailure(message: "Вход отменён")) }
            }
            web.presentationContextProvider = self
            browser = web
            if !web.start() { continuation.resume(throwing: CloudFailure(message: "Не удалось открыть окно Google")) }
        }
        browser = nil
        try await handleCallback(callback)
    }
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
    func handleCallback(_ url: URL) async throws {
        guard url.scheme == "omnimindai", url.host == "auth", url.path == "/callback" else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let e = items.first(where: { $0.name == "error_description" })?.value { throw CloudFailure(message: e) }
        guard let code = items.first(where: { $0.name == "code" })?.value,
              let verifier = KeychainService.shared.read(for: .cloudVerifier) else {
            throw CloudFailure(message: "Ссылка не содержит действительного кода. Откройте её на устройстве, с которого отправлен запрос.")
        }
        let recovery = KeychainService.shared.read(for: .cloudPendingRecovery) == "1"
        try accept(await request("/auth/v1/token?grant_type=pkce", body: json(["auth_code": code, "code_verifier": verifier])))
        recoveryRequired = recovery
        if recovery { KeychainService.shared.save("1", for: .cloudRecovery) }
        KeychainService.shared.delete(for: .cloudVerifier)
        KeychainService.shared.delete(for: .cloudPendingRecovery)
    }
    func accessToken() async throws -> String {
        guard let current = session else { throw CloudFailure(message: "Войдите в аккаунт") }
        if (current.expiration ?? .distantPast) > Date().addingTimeInterval(60) { return current.access_token }
        try Task.checkCancellation()
        // All simultaneous callers for the same login await one refresh.
        let version = sessionVersion
        let pending:Task<String,Error>
        if let shared = refresh, shared.session == version {
            pending = shared.task
        } else {
            let id = UUID()
            pending = Task { @MainActor [self] in
                defer { if refresh?.id == id { refresh = nil } }
                try Task.checkCancellation()
                guard sessionVersion == version else { throw CancellationError() }
                let data = try await request("/auth/v1/token?grant_type=refresh_token",body:json(["refresh_token":current.refresh_token]))
                try Task.checkCancellation()
                let next = try JSONDecoder().decode(CloudSession.self,from:data)
                guard sessionVersion == version, next.user.id == current.user.id else { throw CancellationError() }
                try persist(next)
                return next.access_token
            }
            refresh = (id,version,pending)
        }
        let token = try await pending.value
        try Task.checkCancellation()
        guard session?.user.id == current.user.id, session?.access_token == token else { throw CancellationError() }
        return token
    }
    func signOut() async {
        let token = session?.access_token
        sessionVersion = UUID()
        refresh?.task.cancel()
        refresh = nil
        session = nil
        recoveryRequired = false
        for key in [KeychainService.KeyName.cloudSession, .cloudVerifier, .cloudPendingRecovery, .cloudRecovery] { KeychainService.shared.delete(for: key) }
        if let token { _ = try? await request("/auth/v1/logout?scope=local", token: token) }
    }
}
