import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appState: AppViewModel
    @State private var savedToast: Bool = false

    let geminiModels = [
        "gemini-2.5-flash",
        "gemini-2.5-pro",
        "gemini-2.0-flash"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Вставьте Gemini API Key (AIza...)", text: $appState.geminiAPIKey)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)

                    Picker("Основная модель Gemini", selection: $appState.selectedGeminiModel) {
                        ForEach(geminiModels, id: \.self) { m in
                            Text(m).tag(m)
                        }
                    }
                } header: {
                    Text("Google Gemini & Imagen / Veo")
                } footer: {
                    Text("Ключ шифруется в системном iOS Keychain. Получить ключ можно в Google AI Studio.")
                }

                Section {
                    SecureField("Вставьте Tavily API Key (tvly-...)", text: $appState.tavilyAPIKey)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Поиск в реальном времени (Tavily)")
                } footer: {
                    Text("Позволяет облачным моделям и Консилиуму ИИ искать актуальные новости и факты в сети.")
                }

                Section {
                    Button {
                        appState.saveKeys()
                        savedToast = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            savedToast = false
                        }
                    } label: {
                        HStack {
                            Spacer()
                            Text(savedToast ? "Ключи сохранены в Keychain ✓" : "Сохранить ключи")
                                .bold()
                            Spacer()
                        }
                    }
                    .foregroundColor(savedToast ? .green : .indigo)
                }
            }
            .navigationTitle("Настройки API")
        }
    }
}
