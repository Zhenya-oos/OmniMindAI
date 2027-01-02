import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appState: AppViewModel
    @ObservedObject private var feedback = HapticSoundService.shared
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: Field?
    @State private var keychainSavedBanner: Bool = false
    @State private var catalogPickerField: Field?
    
    enum Field: Hashable, Identifiable {
        var id: Self { self }
        case displayName
        case geminiKey
        case tavilyKey
        case openRouterKey
        case userProfile
        case customTextModel
        case customImageModel
        case customArchitectModel
        case customCriticModel
        case customSynthesizerModel
    }
    
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 27, weight: .semibold))
                            .foregroundStyle(OmniTheme.neonGradient)
                            .frame(width: 56, height: 56)
                            .background(OmniTheme.elevatedCard, in: RoundedRectangle(cornerRadius: 16))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("OmniMind AI").font(.title2.bold())
                            Text("Версия \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—") · сборка \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—")").font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 8)
                }.listRowBackground(OmniTheme.graphiteCard)
                Section("Каталог интерфейса") {
                    DisclosureGroup("Параметры · версия \(appState.releaseCatalog.revision)") {
                        Toggle("Обновлять при запуске",isOn:$appState.automaticCatalog)
                        Text("Загружает подписи, сведения о тарифах и размер миниатюр из Supabase. Доступ и оплату определяет провайдер.").font(.caption).foregroundStyle(.secondary)
                        Button("Проверить обновления") { Task { await appState.syncReleaseCatalog() } }
                        if appState.releaseCatalog.revision > 0 {
                            Button("Откатить каталог") { appState.restoreCatalog() }
                        }
                        if !appState.catalogNotice.isEmpty { Text(appState.catalogNotice).font(.footnote) }
                    }.disabled(appState.catalogBusy)
                }
                Section("Личное") {
                    NavigationLink { OmniDashboard() } label: {
                        Label("Мой агент", systemImage: appState.agent.options.avatar)
                    }
                    settingsLink("Аккаунт и синхронизация", subtitle: "Google, email, облако", icon: "person.crop.circle.badge.checkmark", color: .cyan) { CloudAccountView(account: appState.cloudAccount) }
                    settingsLink("Персонализация", subtitle: "Имя, язык, отклик", icon: "person.crop.circle", color: .cyan) { personalSection }
                    settingsLink("Ручной профиль", subtitle: "Постоянные сведения", icon: "brain.head.profile", color: .purple) { memorySection }
                }
                if let failure = appState.keySaveFailure {
                    Section { Text(failure).font(.footnote).foregroundStyle(.orange) }
                }
                Section("Искусственный интеллект") {
                    settingsLink("Модели ИИ", subtitle: "Чат и изображения", icon: "sparkles", color: .blue) { modelsSection }
                    settingsLink("Консилиум", subtitle: "OpenRouter и роли моделей", icon: "person.3.fill", color: .purple) { councilSection }
                    settingsLink("Подключения", subtitle: "API и веб-поиск", icon: "key.fill", color: .mint) { connectionsSection }
                    settingsLink("Диагностика", subtitle: "Запросы и последняя ошибка API", icon: "stethoscope", color: .orange) {
                        Section {
                            Text(appState.lastAPIDiagnostic ?? "Ошибок API в этой сессии не зарегистрировано.")
                                .font(.caption).textSelection(.enabled)
                        } header: {
                            Text("Последний сбой")
                        } footer: {
                            Text("Только время, операция, ID модели и код ошибки. Переписки, ключи и сырые ответы API не записываются. Данные не сохраняются после перезапуска.")
                        }
                        APIJournalSection()
                    }
                }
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
                        appState.saveSettings()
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
        .sheet(item: $catalogPickerField) { field in
            settingsCatalogPicker(field)
        }
    }

    @ViewBuilder
    private func settingsCatalogPicker(_ field: Field) -> some View {
        switch field {
        case .customTextModel:
            SettingsCatalogPicker(title: "Модель чата", groups: appState.cloudModelGroups(tier: 0), selection: $appState.selectedTextModel)
        case .customArchitectModel:
            SettingsCatalogPicker(title: "Архитектор", groups: appState.councilModelGroups, selection: $appState.councilArchitectModel)
        case .customCriticModel:
            SettingsCatalogPicker(title: "Критик", groups: appState.councilModelGroups, selection: $appState.councilCriticModel)
        case .customSynthesizerModel:
            SettingsCatalogPicker(title: "Синтезатор", groups: appState.councilModelGroups, selection: $appState.councilSynthesizerModel)
        default:
            EmptyView()
        }
    }
    
    private func settingsLink<Content: View>(_ title: LocalizedStringKey, subtitle: LocalizedStringKey, icon: String, color: Color, @ViewBuilder content: @escaping () -> Content) -> some View {
        NavigationLink {
            Form { content() }
                .scrollContentBackground(.hidden)
                .background(OmniTheme.oledBlack.ignoresSafeArea())
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .onDisappear { appState.saveSettings() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(color).frame(width: 40, height: 40)
                    .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body.weight(.medium))
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 5)
        }.listRowBackground(OmniTheme.graphiteCard)
    }

    private var personalSection: some View {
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
                
    }

    private var memorySection: some View {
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

                    }
                    
                    if !appState.userProfile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button(role: .destructive) {
                            appState.userProfile = ""

                        } label: {
                            Label("Очистить ручной профиль", systemImage: "trash")
                                .font(.caption)
                        }
                    }
                } header: {
                    Label("О пользователе (Долгосрочная память)", systemImage: "brain.head.profile")
                } footer: {
                    Text("При включённой персонализации профиль передаётся моделям, включая облако и консилиум. Синхронизируется с настройками аккаунта отдельно от автоматической памяти.")
                }
                .listRowBackground(OmniTheme.graphiteCard)
                
    }

    @ViewBuilder
    private var councilSection: some View {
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
                    
                } header: {
                    Label("Подключение", systemImage: "key.fill")
                }.listRowBackground(OmniTheme.graphiteCard)
                Section {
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
                        title: "Архитектор",
                        placeholder: "ID модели Архитектора (например: openrouter/free)",
                        selection: $appState.councilArchitectModel,
                        field: .customArchitectModel
                    )
                    
                    councilRolePickerRow(
                        title: "Критик",
                        placeholder: "ID модели Критика",
                        selection: $appState.councilCriticModel,
                        field: .customCriticModel
                    )
                    
                    councilRolePickerRow(
                        title: "Синтезатор",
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
                    Label("Состав консилиума", systemImage: "person.3.sequence.fill")
                } footer: {
                    Text("Модели с пометкой «Бесплатно» (:free) и «Авто-выбор» работают через OpenRouter при балансе $0. Статус и остаток лимита проверяются через OpenRouter API (/api/v1/key).")
                }
                .listRowBackground(OmniTheme.graphiteCard)
                
    }

    @ViewBuilder
    private var connectionsSection: some View {
                Section {
                    Text("Gemini").font(.subheadline.weight(.semibold))
                    SecureField("API-ключ Gemini", text: $appState.geminiApiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .geminiKey)
                    
                    Text("AnyModel").font(.subheadline.weight(.semibold))
                    SecureField("API-ключ AnyModel", text: $appState.anyModelApiKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Toggle("Потоковые ответы AnyModel", isOn: $appState.anyModelStreaming)
                    Toggle("Разрешить новые платные маршруты AnyModel", isOn: $appState.allowPaidAnyChat)
                    Text("Ранее разрешённые модели сохраняются. Новые маршруты с неизвестным тарифом не запускаются.").font(.caption2).foregroundStyle(.secondary)
                    Text("Запросы выбранных моделей передаются AnyModel. Ключ хранится на этом устройстве. Бесплатность и квоты зависят от провайдера.").font(.caption).foregroundStyle(.secondary)
                    Text("Tavily").font(.subheadline.weight(.semibold))
                    if !appState.lastWebQueries.isEmpty {
                        DisclosureGroup("Последние запросы к поиску") {
                            ForEach(appState.lastWebQueries, id: \.self) { query in
                                Text(query).font(.footnote).textSelection(.enabled)
                            }
                        }
                    }
                    SecureField("API-ключ Tavily", text: $appState.tavilyApiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .tavilyKey)
                    
                    Button {
                        focusedField = nil
                        appState.saveSettings()
                        keychainSavedBanner = false
                        guard appState.keySaveFailure == nil else { return }
                        HapticSoundService.shared.success()
                        Task { await appState.verifyOpenRouterKey(force:true) }
                        keychainSavedBanner = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                            keychainSavedBanner = false
                        }
                    } label: {
                        HStack {
                            Label(
                                keychainSavedBanner ? "Настройки сохранены" : "Сохранить ключи",
                                systemImage: keychainSavedBanner ? "checkmark.circle.fill" : "checkmark.shield.fill"
                            )
                            .foregroundColor(keychainSavedBanner ? .green : OmniTheme.neonCyan)
                        }
                    }
                    if let failure = appState.keySaveFailure {
                        Text(failure).font(.footnote).foregroundStyle(.orange)
                    }
                } header: {
                    Text("Прямые API-ключи (Хранятся в iOS Keychain)")
                }
                .listRowBackground(OmniTheme.graphiteCard)
                
    }

    private var modelsSection: some View {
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
                    .disabled(appState.isRefreshingModels)
                    
                    if let status = appState.modelsStatusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundColor(isPositiveStatus(status) ? .green : .orange)
                    }
                    
                    Toggle("Разрешить платные модели OpenRouter в чате", isOn: $appState.allowPaidRouterChat)
                    Toggle("Разрешить автовыбор OpenRouter с переменным тарифом", isOn: $appState.allowVariableRouter)
                    Text("По умолчанию выключено. Premium-запросы оплачиваются по тарифам выбранного API; автоматического перехода на платный маршрут нет.")
                        .font(.caption2).foregroundStyle(.secondary)
                    googleModelPickerRow(
                        title: "Модель чата",
                        placeholder: "Или впиши имя модели чата вручную",
                        selection: $appState.selectedTextModel,
                        options: appState.chatTextModels,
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
                    
                } header: {
                    Text("Модели чата и изображений")
                } footer: {
                    Text("Нажми «Обновить список моделей с сервера», чтобы автоматически загрузить все модели, доступные твоему API-ключу.")
                }
                .listRowBackground(OmniTheme.graphiteCard)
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
        title: LocalizedStringKey,
        placeholder: LocalizedStringKey,
        selection: Binding<String>,
        field: Field
    ) -> some View {
        let info = ModelBrandFormatter.format(selection.wrappedValue)
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                ModelBrandIcon(model: selection.wrappedValue, size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(info.shortModelName).font(.subheadline.weight(.semibold)).lineLimit(2)
                    Text(info.vendorName + (info.isFreeTier ? " • Free" : " • Premium")).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Button {
                    catalogPickerField = field
                } label: {
                    Image(systemName: "chevron.up.chevron.down").font(.caption.bold()).foregroundStyle(OmniTheme.neonCyan).padding(10)
                }.buttonStyle(.plain).accessibilityLabel("Выбрать модель")
            }
            DisclosureGroup("Ввести ID вручную") {
                TextField(placeholder, text: selection).font(.caption2).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().focused($focusedField, equals: field)
            }.font(.caption2).tint(.secondary)
        }.padding(12).background(OmniTheme.elevatedCard, in: RoundedRectangle(cornerRadius: 14))
        .onChange(of: selection.wrappedValue) { _, _ in appState.saveSettings() }
    }
    
    @ViewBuilder
    private func googleModelPickerRow(
        title: LocalizedStringKey,
        placeholder: LocalizedStringKey,
        selection: Binding<String>,
        options: [String],
        useBrandFormatter: Bool,
        field: Field
    ) -> some View {
        if useBrandFormatter {
            Button {
                catalogPickerField = field
            } label: {
                HStack {
                    Text(title).foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text(ModelBrandFormatter.format(selection.wrappedValue).shortModelName)
                        .lineLimit(2).foregroundStyle(.secondary)
                    if !appState.isChatModelAvailable(selection.wrappedValue) {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(OmniTheme.neonCyan)
                }
            }.buttonStyle(.plain)
            .onChange(of: selection.wrappedValue) { _, _ in appState.saveSettings() }
        } else {
            let current = selection.wrappedValue
            let optionIDs = Set(options)
            let effectiveList = current.isEmpty || optionIDs.contains(current) ? options : [current] + options
            let groups = Dictionary(grouping: MediaGenerationPolicy.merged(effectiveList, with: [])) { ModelBrandFormatter.format($0).vendorName }
            Picker(title, selection: selection) {
                ForEach(groups.keys.sorted(), id: \.self) { vendor in
                    Section(vendor) {
                        ForEach(groups[vendor] ?? [], id: \.self) { model in
                            let info = ModelBrandFormatter.format(model)
                            Label(info.fullDisplayName + (optionIDs.contains(model) ? "" : " • недоступна"), systemImage: info.iconSystemName).tag(model)
                        }
                    }
                }
            }
            .onChange(of: selection.wrappedValue) { _, _ in appState.saveSettings() }
        }

        DisclosureGroup("ID модели") {
        TextField(placeholder, text: selection)
            .font(.caption)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focusedField, equals: field)
        }
    }
    
    private func isPositiveStatus(_ message: String) -> Bool {
        let lower = message.lowercased()
        if lower.contains("не ") || lower.contains("ошибк") || lower.contains("сбой") {
            return false
        }
        return lower.contains("успешно") || lower.contains("загружено") || lower.contains("установлен") || lower.contains("отключён")
    }
}


// A settings row must not instantiate hundreds of native Menu items on every
// parent view update. Open a lazy, two-level list only on explicit selection.
private struct SettingsCatalogPicker: View {
    let title: LocalizedStringKey
    let groups: [String: [String]]
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppViewModel
    @State private var provider = "Все"
    @State private var tier = 0
    @State private var search = ""
    @State private var filtered: [String: [String]] = [:]
    private func refresh() {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        filtered = groups.reduce(into: [:]) { result, group in
            let matches = group.value.filter { id in
                let brand = ModelBrandFormatter.format(id)
                let label = appState.modelTariffLabel(id)
                let tariffOK = tier == 0 || (tier == 1 ? label == "Free" : label.hasPrefix("Premium") || label == "Переменный тариф")
                return tariffOK && (provider == "Все" || appState.modelProvider(id) == provider) && (query.isEmpty || brand.shortModelName.localizedCaseInsensitiveContains(query) || id.localizedCaseInsensitiveContains(query) || group.key.localizedCaseInsensitiveContains(query))
            }
            if !matches.isEmpty { result[group.key] = matches }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Поставщик API", selection: $provider) { ForEach(["Все", "AnyModel", "OpenRouter", "Google"], id: \.self) { Text($0).tag($0) } }.pickerStyle(.segmented)
                    Picker("Тариф", selection: $tier) { Text("Все").tag(0); Text("Free").tag(1); Text("Premium").tag(2) }.pickerStyle(.segmented)
                    TextField("Поиск модели", text: $search).autocorrectionDisabled()
                }
                if filtered.isEmpty {
                    Text("Нет доступных моделей").foregroundStyle(.secondary)
                }
                ForEach(filtered.keys.sorted(), id: \.self) { vendor in
                    NavigationLink {
                        List(filtered[vendor] ?? [], id: \.self) { model in
                            let brand = ModelBrandFormatter.format(model)
                            Button {
                                selection = model
                                appState.saveSettings()
                                dismiss()
                            } label: {
                                HStack {
                                    ModelBrandIcon(model: model, size: 30)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(brand.shortModelName).foregroundStyle(.primary)
                                        Text(appState.modelProvider(model) + " · " + appState.modelTariffLabel(model)).font(.caption2).foregroundStyle(.secondary)
                                        Text(appState.modelCapabilitiesLabel(model)).font(.caption2).foregroundStyle(.secondary)
                                        Text(AnyModelCatalog.rawID(model)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    if model == selection { Image(systemName: "checkmark").foregroundStyle(OmniTheme.neonCyan) }
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }.navigationTitle(vendor)
                    } label: {
                        HStack {
                            Text(vendor)
                            Spacer()
                            Text("\(filtered[vendor]?.count ?? 0)").foregroundStyle(.secondary)
                            if filtered[vendor]?.contains(selection) == true {
                                Image(systemName: "checkmark").foregroundStyle(OmniTheme.neonCyan)
                            }
                        }
                    }
                }
            }
            .navigationTitle(title)
            .onAppear { refresh() }
            .onChange(of: provider) { _, _ in refresh() }
            .onChange(of: tier) { _, _ in refresh() }
            .onChange(of: search) { _, _ in refresh() }
            .onChange(of: groups) { _, _ in refresh() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
        }
    }
}


private struct APIJournalSection: View {
    @State private var entries: [APIJournalEntry] = []
    var body: some View {
        Section("Журнал API (до 200 запросов)") {
            Button("Обновить журнал") { entries = APIRequestJournal.shared.snapshot() }
            Button("Очистить", role: .destructive) { APIRequestJournal.shared.clear(); entries = [] }
            if entries.isEmpty { Text("Нет записей. Журнал хранится только до перезапуска.").font(.caption) }
            ForEach(entries) { row in
                VStack(alignment: .leading, spacing: 4) {
                    Text(row.provider + " · " + row.purpose).font(.caption.bold())
                    if let t = row.headersTime { Text(String(format:"Заголовки %.2f с",t)) }
                    if let t = row.lineTime { Text(String(format:"Первая строка %.2f с",t)) }
                    if !row.transitions.isEmpty { Text(row.transitions.joined(separator:" · ")) }
                    if let first = row.firstText {
                        Text(String(format:"Первый текст · %.2f с  ·  обновлений потока %d",first,row.textUpdates)).font(.caption2)
                    }
                    Text(row.started.formatted(date: .abbreviated, time: .standard) + " · " + row.status + " · " + String(format: "%.2f с", row.elapsed)).font(.caption2)
                    Text("Запрошена: " + row.requested).font(.caption2)
                    Text("Ответила: " + (row.actual ?? "не сообщено")).font(.caption2)
                    Text("Токены: " + (row.input.map { String($0) } ?? "—") + " / " + (row.output.map { String($0) } ?? "—")).font(.caption2)
                    Text("Стоимость: " + (row.costUSD.map { String(format: "$%.9f", $0) } ?? "не сообщена API")).font(.caption2)
                }.textSelection(.enabled)
            }
        }.onAppear { entries = APIRequestJournal.shared.snapshot() }
    }
}
