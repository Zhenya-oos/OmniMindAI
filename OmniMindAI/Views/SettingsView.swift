import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appState: AppViewModel
    @FocusState private var focusedField: Field?
    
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
                                .foregroundColor(.secondary.opacity(0.7))
                                .font(.subheadline)
                                .padding(.top, 8)
                                .padding(.leading, 4)
                        }
                        
                        TextEditor(text: $appState.userProfile)
                            .frame(minHeight: 110)
                            .focused($focusedField, equals: .userProfile)
                            .onChange(of: appState.userProfile) { _, _ in
                                appState.saveSettings()
                            }
                    }
                } header: {
                    Label("О пользователе (Долгосрочная память)", systemImage: "brain.head.profile")
                } footer: {
                    Text("Эта информация передаётся в каждый диалог и сохраняется даже при создании нового чата.")
                }
                
                // MARK: - 2. OpenRouter (OAuth в 1 клик) и Настройка Консилиума
                Section {
                    if appState.openRouterApiKey.isEmpty {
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
                            Label("OpenRouter подключён", systemImage: "checkmark.seal.fill")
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
                    VStack(alignment: .leading, spacing: 4) {
                        Picker("🏛 Архитектор", selection: $appState.councilArchitectModel) {
                            ForEach(appState.availableOpenRouterModels, id: \.self) { model in
                                Text(model).tag(model)
                            }
                        }
                        .onChange(of: appState.councilArchitectModel) { _, _ in
                            appState.saveSettings()
                        }
                        
                        TextField("ID модели Архитектора (например: google/gemma-3-27b-it:free)", text: $appState.councilArchitectModel)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focusedField, equals: .customArchitectModel)
                            .onChange(of: appState.councilArchitectModel) { _, _ in
                                appState.saveSettings()
                            }
                    }
                    
                    // Агент 2: Критик
                    VStack(alignment: .leading, spacing: 4) {
                        Picker("🔍 Критик", selection: $appState.councilCriticModel) {
                            ForEach(appState.availableOpenRouterModels, id: \.self) { model in
                                Text(model).tag(model)
                            }
                        }
                        .onChange(of: appState.councilCriticModel) { _, _ in
                            appState.saveSettings()
                        }
                        
                        TextField("ID модели Критика", text: $appState.councilCriticModel)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focusedField, equals: .customCriticModel)
                            .onChange(of: appState.councilCriticModel) { _, _ in
                                appState.saveSettings()
                            }
                    }
                    
                    // Агент 3: Синтезатор
                    VStack(alignment: .leading, spacing: 4) {
                        Picker("⚡️ Синтезатор", selection: $appState.councilSynthesizerModel) {
                            ForEach(appState.availableOpenRouterModels, id: \.self) { model in
                                Text(model).tag(model)
                            }
                        }
                        .onChange(of: appState.councilSynthesizerModel) { _, _ in
                            appState.saveSettings()
                        }
                        
                        TextField("ID модели Синтезатора", text: $appState.councilSynthesizerModel)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .focused($focusedField, equals: .customSynthesizerModel)
                            .onChange(of: appState.councilSynthesizerModel) { _, _ in
                                appState.saveSettings()
                            }
                    }
                    
                    if let orStatus = appState.openRouterStatusMessage {
                        Text(orStatus)
                            .font(.caption)
                            .foregroundColor(orStatus.hasPrefix("Ошибка") ? .red : .green)
                    }
                } header: {
                    Label("Консилиум ИИ и OpenRouter", systemImage: "person.3.sequence.fill")
                } footer: {
                    Text("Если на балансе OpenRouter $0, выбери модели с окончанием :free — они работают бесплатно. Если OpenRouter не подключён, Консилиум автоматически работает через твой ключ Google AI Studio.")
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
                    } label: {
                        Label("Сохранить ключи в Keychain", systemImage: "checkmark.shield.fill")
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
                    .disabled(appState.isRefreshingModels || appState.geminiApiKey.isEmpty)
                    
                    if let status = appState.modelsStatusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundColor(status.hasPrefix("Ошибка") ? .red : .green)
                    }
                    
                    Picker("Модель чата", selection: $appState.selectedTextModel) {
                        ForEach(appState.availableTextModels, id: \.self) { model in
                            Text(model).tag(model)
                        }
                    }
                    .onChange(of: appState.selectedTextModel) { _, _ in
                        appState.saveSettings()
                    }
                    
                    TextField("Или впиши имя модели чата вручную", text: $appState.selectedTextModel)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .customTextModel)
                        .onChange(of: appState.selectedTextModel) { _, _ in
                            appState.saveSettings()
                        }
                    
                    Picker("Модель изображений", selection: $appState.selectedImageModel) {
                        ForEach(appState.availableImageModels, id: \.self) { model in
                            Text(model).tag(model)
                        }
                    }
                    .onChange(of: appState.selectedImageModel) { _, _ in
                        appState.saveSettings()
                    }
                    
                    TextField("Или впиши модель изображений вручную", text: $appState.selectedImageModel)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .customImageModel)
                        .onChange(of: appState.selectedImageModel) { _, _ in
                            appState.saveSettings()
                        }
                    
                    Picker("Модель видео (Veo)", selection: $appState.selectedVideoModel) {
                        ForEach(appState.availableVideoModels, id: \.self) { model in
                            Text(model).tag(model)
                        }
                    }
                    .onChange(of: appState.selectedVideoModel) { _, _ in
                        appState.saveSettings()
                    }
                    
                    TextField("Или впиши модель видео вручную", text: $appState.selectedVideoModel)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .customVideoModel)
                        .onChange(of: appState.selectedVideoModel) { _, _ in
                            appState.saveSettings()
                        }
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
}
