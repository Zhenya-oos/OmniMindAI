import SwiftUI

struct CloudAccountView: View {
    @EnvironmentObject private var appState: AppViewModel
    @ObservedObject var account: CloudAccountService
    @State private var email = ""
    @State private var password = ""
    @State private var message = ""
    @State private var importGuest = true
    @State private var confirmSignOut = false

    var body: some View {
        Group {
            Section("Аккаунт OmniMind AI") {
                if account.recoveryRequired {
                    Text("Введите новый пароль (не менее 8 символов).")
                    SecureField("Новый пароль", text: $password).textContentType(.newPassword)
                    Button("Сохранить пароль") { run { try await account.changePassword(password); password = ""; message = "Пароль изменён" } }
                        .disabled(password.count < 8)
                } else if let user = account.session?.user {
                    Label(LocalizedStringKey(user.email ?? "Аккаунт подключён"), systemImage: "person.crop.circle.badge.checkmark")
                    Text(appState.cloudStatus).font(.caption).foregroundStyle(.secondary)
                    Button("Синхронизировать сейчас") { Task { await appState.syncCloudNow() } }
                } else {
                    Text("Гостевой режим — локальные чаты и модели доступны без аккаунта.").font(.caption).foregroundStyle(.secondary)
                    Toggle("Перенести гостевые чаты при первом входе", isOn: $importGuest)
                    Text("Гостевые данные остаются на устройстве. При включённом переносе их копия отправляется в ваш аккаунт.").font(.caption2).foregroundStyle(.secondary)
                    Button { run { try await account.google() } } label: {
                        Text("Войти через Google")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(.white, in: RoundedRectangle(cornerRadius: 8))
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.plain)
                    TextField("Email", text: $email).textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Пароль", text: $password).textContentType(.password)
                    Button("Войти") { run { try await account.signIn(email: trimmedEmail, password: password); password = "" } }.disabled(trimmedEmail.isEmpty || password.isEmpty)
                    Button("Создать аккаунт") {
                        run {
                            let signedIn = try await account.signUp(email: trimmedEmail, password: password)
                            password = ""
                            if !signedIn { message = "Проверьте почту и откройте ссылку подтверждения на этом устройстве." }
                        }
                    }.disabled(trimmedEmail.isEmpty || password.count < 8)
                    Button("Восстановить пароль") { run { try await account.sendRecovery(email: trimmedEmail); message = "Если адрес зарегистрирован, письмо будет отправлено. Откройте ссылку на этом устройстве." } }.disabled(trimmedEmail.isEmpty)
                }
                if account.session != nil {
                    Button("Выйти из аккаунта", role: .destructive) { confirmSignOut = true }
                }
                if appState.cloudBusy { ProgressView() }
                if !message.isEmpty { Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
            }
            .listRowBackground(OmniTheme.graphiteCard)
        }
        .disabled(appState.cloudBusy || appState.isSending)
        .confirmationDialog("Локальные данные останутся на устройстве. Серверные подборки продолжат работу до приостановки в центре активности. Выйти?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Выйти", role: .destructive) { run {
                if appState.agent.options.push {
                    let deadline = ProcessInfo.processInfo.systemUptime + 8
                    while appState.remoteBusy && ProcessInfo.processInfo.systemUptime < deadline {
                        try await Task.sleep(nanoseconds:150_000_000)
                    }
                    try Task.checkCancellation()
                    let confirmed = await appState.remoteCommand("device")
                    if !confirmed {
                        message = "Сервер не подтвердил отключение устройства от push."
                    }
                    appState.agent.options.push = false
                    UIApplication.shared.unregisterForRemoteNotifications()
                }
                await account.signOut(); password = ""
            } }
        }
    }
    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func run(_ action: @escaping () async throws -> Void) {
        message = ""
        UserDefaults.standard.set(importGuest, forKey: "omni_import_guest")
        Task {
            do { try await appState.cloudAuthAction(importGuest: importGuest, action: action) }
            catch { message = error.localizedDescription }
        }
    }
}
