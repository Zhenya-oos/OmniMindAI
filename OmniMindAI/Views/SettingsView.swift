import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appState: AppViewModel
    @FocusState private var focusedField: Field?
    @State private var keychainSavedBanner: Bool = false
    
    enum Field: Hashable {
        case geminiKey
        case tavilyKey
        case openRouterKey
        case userProfile
        case customTextModel
        case customImageModel
        case customVideoModel
        case customArchitectModel
        case customCriticModel
        case customSynthesizerModel
    }
    
    var body: some View {
        NavigationStack {
            Form {
                // MARK: - 1. Долгосрочная память о пользователе
                Section {
                    ZStack(alignment: .topLeading) {
                        if appState.userProfile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("Напиши здесь всё, что ИИ должен помнить о тебе всегда: твои проекты, предпочтения, стек технологий, стиль общения...")
                                .foregroundColor(.secondary.opacity(0.75))
                                .font(.subheadline)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                                .allowsHitTesting(false)
                        }
                        
                        TextEditor(text: $appState.userProfile)
                            .scrollContentBackground(.hidden)
                            .frame(minHeight: 110)
                            .focused($focusedField, equals: .userProfile)
                            .onChange(of: appState.userProfile) { _, newValue in
                                UserDefaults.standard.set(newValue, forKey: "omnimind_user_profile")
                            }
                    }
                    
                    if !appState.userProfile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button(role: .destructive) {
                            appState.userProfile = ""
                            UserDefaults.standard.set("", forKey: "omnimind_user_profile")
                        } label: {
                            Label("Очистить память о пользователе", systemImage: "trash")
                                .font(.caption)
                        }
                    }
                } header: {
                    Label("О пользователе (Долгосрочная память)", systemImage: "brain.head.profile")
                } footer: {
                    Text("Эта информация передаётся в каждый диалог (включая облачные модели и Консилиум) и сохраняется при создании нового чата.")
                }
                
                // MARK: - 2. OpenRouter (OAuth в 1 клик) и Настройка Консилиума
                Section {
                    if appState.openRouterApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            focusedField = nil
                            Task {
                                await appState.connectOpenRouterInOneClick()
                            }
                        } label: {
                            HStack {
                                if appState.isConnectingOpenRouter {
                                    ProgressView()
                                        .padding(.trailing, 6)
                                    Text("Подключение OpenRouter...")
                                } else {
                                    Label("Войти через OpenRouter (1 клик)", systemImage: "person.badge.key.fill")
                                        .fontWeight(.semibold)
                                }
                            }
                        }
                        .disabled(appState.isConnectingOpenRouter)
                    } else {
                        HStack {
                            Label("Ключ OpenRouter сохранён", systemImage: "checkmark.seal.fill")
                                .foregroundColor(.green)
                            Spacer()
                            Button("Выйти", role: .destructive) {
                                appState.disconnectOpenRouter()
                            }
                            .font(.caption)
                        }
                    }
                    
                    SecureField("Или вставь OpenRouter Key вручную (sk-or-...)", text: $appState.openRouterApiKey)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .openRouterKey)
                        .onChange(of: appState.openRouterApiKey) { _, _ in
                            appState.saveSettings()
                        }
                    
                    Button {
                        focusedField = nil
                        Task {
                            await appState.refreshOpenRouterModels()
                        }
                    } label: {
                        Label("Обновить каталог моделей OpenRouter", systemImage: "arrow.triangle.2.circlepath")
                            .font(.subheadline)
                    }
                    .disabled(appState.isConnectingOpenRouter)
                    
                    // Быстрые пресеты состава Консилиума
                    HStack(spacing: 10) {
                        Button {
                            appState.applyFreeCouncilPreset()
                        } label: {
                            Text("Бесплатный состав ($0)")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.green)
                        
                        Button {
                            appState.applyProCouncilPreset()
                        } label: {
                            Text("Pro-состав (GPT/Claude)")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.blue)
                    }
                    
                    // Агент 1: Архитектор
                    councilRolePickerRow(
                        title: "🏛 Архитектор",
                        placeholder: "ID модели Архитектора (например: openrouter/free)",
                        selection: $appState.councilArchitectModel,
                        field: .customArchitectModel
                    )
                    
                    // Агент 2: Критик
                    councilRolePickerRow(
                        title: "🔍 Критик",
                        placeholder: "ID модели Критика",
                        selection: $appState.councilCriticModel,
                        field: .customCriticModel
                    )
                    
                    // Агент 3: Синтезатор
                    councilRolePickerRow(
                        title: "⚡️ Синтезатор",
                        placeholder: "ID модели Синтезатора",
                        selection: $appState.councilSynthesizerModel,
                        field: .customSynthesizerModel
                    )
                    
                    if let orStatus = appState.openRouterStatusMessage {
                        Text(orStatus)
                            .font(.caption)
                            .foregroundColor(isPositiveStatus(orStatus) ? .green : .orange)
                    }
                } header: {
                    Label("Консилиум ИИ и OpenRouter", systemImage: "person.3.sequence.fill")
                } footer: {
                    Text("Модели с пометкой «Бесплатно» (:free) и «Авто-выбор» работают через OpenRouter при балансе $0. Если ключ OpenRouter не указан, Консилиум работает через Google AI Studio.")
                }
                
                // MARK: - 3. Прямые API-ключи (Google AI Studio & Tavily)
                Section {
                    SecureField("Gemini API Key (AIza...)", text: $appState.geminiApiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .geminiKey)
                    
                    SecureField("Tavily Search API Key (tvly-...)", text: $appState.tavilyApiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .tavilyKey)
                    
                    Button {
                        focusedField = nil
                        appState.saveSettings()
                        keychainSavedBanner = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                            keychainSavedBanner = false
                        }
                    } label: {
                        HStack {
                            Label(
                                keychainSavedBanner ? "Ключи надёжно сохранены в Keychain" : "Сохранить ключи в Keychain",
                                systemImage: keychainSavedBanner ? "checkmark.circle.fill" : "checkmark.shield.fill"
                            )
                            .foregroundColor(keychainSavedBanner ? .green : .blue)
                        }
                    }
                } header: {
                    Text("Прямые API-ключи (Хранятся в iOS Keychain)")
                }
                
                // MARK: - 4. Актуальные модели Google (ListModels)
                Section {
                    Button {
                        focusedField = nil
                        Task {
                            await appState.refreshGoogleModels()
                        }
                    } label: {
                        HStack {
                            if appState.isRefreshingModels {
                                ProgressView()
                                    .padding(.trailing, 6)
                                Text("Загрузка списка моделей...")
                            } else {
                                Label("Обновить список моделей с сервера", systemImage: "arrow.triangle.2.circlepath")
                            }
                        }
                    }
                    .disabled(appState.isRefreshingModels || appState.geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    
                    if let status = appState.modelsStatusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundColor(isPositiveStatus(status) ? .green : .orange)
                    }
                    
                    googleModelPickerRow(
                        title: "Модель чата",
                        placeholder: "Или впиши имя модели чата вручную",
                        selection: $appState.selectedTextModel,
                        options: appState.availableTextModels,
                        useBrandFormatter: true,
                        field: .customTextModel
                    )
                    
                    googleModelPickerRow(
                        title: "Модель изображений",
                        placeholder: "Или впиши модель изображений вручную",
                        selection: $appState.selectedImageModel,
                        options: appState.availableImageModels,
                        useBrandFormatter: false,
                        field: .customImageModel
                    )
                    
                    googleModelPickerRow(
                        title: "Модель видео (Veo)",
                        placeholder: "Или впиши модель видео вручную",
                        selection: $appState.selectedVideoModel,
                        options: appState.availableVideoModels,
                        useBrandFormatter: false,
                        field: .customVideoModel
                    )
                } header: {
                    Text("Модели Google AI")
                } footer: {
                    Text("Нажми «Обновить список моделей с сервера», чтобы автоматически загрузить все модели, доступные твоему API-ключу.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Настройки")
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") {
                        focusedField = nil
                        appState.saveSettings()
                    }
                }
            }
        }
    }
    
    @ViewBuilder
    private func councilRolePickerRow(
        title: String,
        placeholder: String,
        selection: Binding<String>,
        field: Field
    ) -> some View {
        // Гарантируем, что текущий selection всегда присутствует в списке тегов Picker
        let effectiveList: [String] = {
            let current = selection.wrappedValue
            if current.isEmpty || appState.availableOpenRouterModels.contains(current) {
                return appState.availableOpenRouterModels
            }
            return [current] + appState.availableOpenRouterModels
        }()
        
        VStack(alignment: .leading, spacing: 4) {
            Picker(title, selection: selection) {
                ForEach(effectiveList, id: \.self) { model in
                    let info = ModelBrandFormatter.format(model)
                    Label {
                        Text(info.isFreeTier ? "\(info.fullDisplayName) • Бесплатно" : info.fullDisplayName)
                    } icon: {
                        Image(systemName: info.iconSystemName)
                    }
                    .tag(model)
                }
            }
            .onChange(of: selection.wrappedValue) { _, _ in
                appState.saveSettings()
            }
            
            TextField(placeholder, text: selection)
                .font(.caption2)
                .foregroundColor(.secondary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focusedField, equals: field)
        }
    }
    
    @ViewBuilder
    private func googleModelPickerRow(
        title: String,
        placeholder: String,
        selection: Binding<String>,
        options: [String],
        useBrandFormatter: Bool,
        field: Field
    ) -> some View {
        let effectiveList: [String] = {
            let current = selection.wrappedValue
            if current.isEmpty || options.contains(current) {
                return options
            }
            return [current] + options
        }()
        
        Picker(title, selection: selection) {
            ForEach(effectiveList, id: \.self) { model in
                Text(useBrandFormatter ? ModelBrandFormatter.format(model).fullDisplayName : model)
                    .tag(model)
            }
        }
        .onChange(of: selection.wrappedValue) { _, _ in
            appState.saveSettings()
        }
        
        TextField(placeholder, text: selection)
            .font(.caption)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focusedField, equals: field)
    }
    
    private func isPositiveStatus(_ message: String) -> Bool {
        let lower = message.lowercased()
        if lower.contains("не ") || lower.contains("ошибк") || lower.contains("сбой") {
            return false
        }
        return lower.contains("успешно") || lower.contains("загружено") || lower.contains("установлен") || lower.contains("отключён")
    }
}
