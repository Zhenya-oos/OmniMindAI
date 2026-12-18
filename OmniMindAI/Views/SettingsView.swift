import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appState: AppViewModel
    @ObservedObject private var feedback = HapticSoundService.shared
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?
    @State private var keychainSavedBanner: Bool = false
    
    enum Field: Hashable {
        case displayName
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
                // MARK: - 1. Персонализация, язык и отклик (v2.0)
                Section {
                    HStack {
                        Text("Твоё имя")
                            .foregroundColor(.white.opacity(0.85))
                        Spacer()
                        TextField("Женя", text: $appState.userDisplayName)
                            .multilineTextAlignment(.trailing)
                            .foregroundColor(.white)
                            .focused($focusedField, equals: .displayName)
                    }
                    
                    Picker("Язык интерфейса", selection: $appState.appLanguage) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .onChange(of: appState.appLanguage) { _, _ in
                        HapticSoundService.shared.select()
                    }
                    
                    Toggle(isOn: $feedback.isHapticsEnabled) {
                        Label("Тактильный отклик (Haptics)", systemImage: "iphone.radiowaves.left.and.right")
                    }
                    .tint(OmniTheme.neonCyan)
                    
                    Toggle(isOn: $feedback.isSoundEnabled) {
                        Label("Звуки интерфейса", systemImage: "speaker.wave.2")
                    }
                    .tint(OmniTheme.neonCyan)
                } header: {
                    Label("Интерфейс и персонализация", systemImage: "sparkles")
                } footer: {
                    Text("Имя отображается в приветствии на пустом экране. Язык применяется сразу ко всему приложению и голосовому вводу.")
                }
                .listRowBackground(OmniTheme.graphiteCard)
                
                // MARK: - 2. Долгосрочная память о пользователе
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
                .listRowBackground(OmniTheme.graphiteCard)
                
                // MARK: - 3. OpenRouter (OAuth, проверка /api/v1/key и Консилиум)
                Section {
                    let hasORKey = !appState.openRouterApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    
                    if !hasORKey {
                        Button {
                            focusedField = nil
                            Task {
                                await appState.connectOpenRouterInOneClick()
                            }
                        } label: {
                            HStack {
                                if appState.isConnectingOpenRouter {
                                    ProgressView()
                                        .tint(OmniTheme.neonCyan)
                                        .padding(.trailing, 6)
                                    Text("Подключение OpenRouter...")
                                } else {
                                    Label("Войти через OpenRouter (1 клик)", systemImage: "person.badge.key.fill")
                                        .fontWeight(.semibold)
                                        .foregroundStyle(OmniTheme.neonHorizontalGradient)
                                }
                            }
                        }
                        .disabled(appState.isConnectingOpenRouter)
                    } else {
                        HStack {
                            Label("Ключ OpenRouter сохранён", systemImage: "key.fill")
                                .foregroundColor(OmniTheme.neonCyan)
                                .font(.subheadline)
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
                        .submitLabel(.done)
                        .onChange(of: appState.openRouterApiKey) { _, _ in
                            appState.saveSettings()
                        }
                        .onSubmit {
                            focusedField = nil
                            Task {
                                await appState.saveAndVerifySettings()
                            }
                        }
                    
                    if hasORKey {
                        openRouterKeyStatusView
                        
                        Button {
                            focusedField = nil
                            Task {
                                await appState.saveAndVerifySettings()
                            }
                        } label: {
                            HStack {
                                if appState.isCheckingOpenRouterKey {
                                    ProgressView()
                                        .scaleEffect(0.85)
                                        .padding(.trailing, 4)
                                    Text("Проверка ключа...")
                                        .font(.subheadline)
                                } else {
                                    Label("Проверить ключ и лимиты", systemImage: "checkmark.shield")
                                        .font(.subheadline)
                                }
                            }
                        }
                        .disabled(appState.isCheckingOpenRouterKey)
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
                    
                    HStack(spacing: 10) {
                        Button {
                            HapticSoundService.shared.select()
                            appState.applyFreeCouncilPreset()
                        } label: {
                            Text("Бесплатный состав ($0)")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.green)
                        
                        Button {
                            HapticSoundService.shared.select()
                            appState.applyProCouncilPreset()
                        } label: {
                            Text("Pro-состав (GPT/Claude)")
                                .font(.caption.bold())
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(OmniTheme.neonCyan)
                    }
                    
                    councilRolePickerRow(
                        title: "🏛 Архитектор",
                        placeholder: "ID модели Архитектора (например: openrouter/free)",
                        selection: $appState.councilArchitectModel,
                        field: .customArchitectModel
                    )
                    
                    councilRolePickerRow(
                        title: "🔍 Критик",
                        placeholder: "ID модели Критика",
                        selection: $appState.councilCriticModel,
                        field: .customCriticModel
                    )
                    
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
                    Text("Модели с пометкой «Бесплатно» (:free) и «Авто-выбор» работают через OpenRouter при балансе $0. Статус и остаток лимита проверяются через OpenRouter API (/api/v1/key).")
                }
                .listRowBackground(OmniTheme.graphiteCard)
                
                // MARK: - 4. Прямые API-ключи (Google AI Studio & Tavily)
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
                        HapticSoundService.shared.success()
                        Task {
                            await appState.saveAndVerifySettings()
                        }
                        keychainSavedBanner = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                            keychainSavedBanner = false
                        }
                    } label: {
                        HStack {
                            Label(
                                keychainSavedBanner ? "Ключи надёжно сохранены в Keychain" : "Сохранить и проверить ключи",
                                systemImage: keychainSavedBanner ? "checkmark.circle.fill" : "checkmark.shield.fill"
                            )
                            .foregroundColor(keychainSavedBanner ? .green : OmniTheme.neonCyan)
                        }
                    }
                } header: {
                    Text("Прямые API-ключи (Хранятся в iOS Keychain)")
                }
                .listRowBackground(OmniTheme.graphiteCard)
                
                // MARK: - 5. Актуальные модели Google (ListModels)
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
                                    .tint(OmniTheme.neonCyan)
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
                .listRowBackground(OmniTheme.graphiteCard)
            }
            .scrollContentBackground(.hidden)
            .background(OmniTheme.oledBlack.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Закрыть") {
                        HapticSoundService.shared.tap()
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") {
                        let wasORKey = (focusedField == .openRouterKey)
                        focusedField = nil
                        if wasORKey {
                            Task {
                                await appState.saveAndVerifySettings()
                            }
                        } else {
                            appState.saveSettings()
                        }
                    }
                }
            }
        }
    }
    
    @ViewBuilder
    private var openRouterKeyStatusView: some View {
        if let info = appState.openRouterKeyInfo {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundColor(.green)
                    Text("Ключ активен")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.green)
                    Spacer()
                    Text(info.isFreeTier ? "Free Tier" : "Paid / Credits")
                        .font(.caption2.bold())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background((info.isFreeTier ? Color.mint : OmniTheme.neonCyan).opacity(0.16))
                        .foregroundColor(info.isFreeTier ? .mint : OmniTheme.neonCyan)
                        .clipShape(Capsule())
                }
                
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Остаток")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text(info.formattedRemaining)
                            .font(.caption.bold())
                    }
                    Divider().frame(height: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Лимит")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text(info.formattedLimit)
                            .font(.caption.bold())
                    }
                    Divider().frame(height: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Расход")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Text(info.formattedUsage)
                            .font(.caption.bold())
                    }
                }
                
                if let label = info.label, !label.isEmpty {
                    Text("Метка: \(label) • проверено \(info.checkedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .padding(10)
            .background(Color.green.opacity(0.10))
            .cornerRadius(10)
        } else if let err = appState.openRouterKeyError {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.red)
                    .font(.caption)
                    .padding(.top, 2)
                Text(err)
                    .font(.caption)
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .background(Color.red.opacity(0.10))
            .cornerRadius(10)
        }
    }
    
    @ViewBuilder
    private func councilRolePickerRow(
        title: String,
        placeholder: String,
        selection: Binding<String>,
        field: Field
    ) -> some View {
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
