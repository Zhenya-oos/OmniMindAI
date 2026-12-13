import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appState: AppViewModel
    @FocusState private var focusedField: Field?
    
    enum Field: Hashable {
        case geminiKey
        case tavilyKey
        case userProfile
        case customTextModel
        case customImageModel
        case customVideoModel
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
                
                // MARK: - 2. API Ключи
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
                    Text("API-ключи (Хранятся в iOS Keychain)")
                }
                
                // MARK: - 3. Актуальные модели Google (ListModels)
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
                    
                    // Выбор модели для чата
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
                    
                    // Выбор модели для картинок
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
                    
                    // Выбор модели для видео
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
