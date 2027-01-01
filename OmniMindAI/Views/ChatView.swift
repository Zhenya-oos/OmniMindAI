import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

struct ChatView: View {
    @EnvironmentObject var appState: AppViewModel
    @ObservedObject private var llmService = LocalLLMService.shared
    
    @State private var isShowingQuickMenu = false
    @State private var isShowingModelPicker = false
    @State private var activeDestination: MenuDestination? = nil
    @State private var showCode = false
    @State private var isShowingAttachmentSheet = false
    @State private var pendingAttachmentAction: AttachmentSheetAction? = nil
    
    @State private var isShowingPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isShowingCamera = false
    @State private var isShowingTextScanner = false
    @State private var isShowingLiveVoice = false
    @State private var liveSessionID: UUID?
    @State private var followStream = true
    
    @FocusState private var isInputFocused: Bool
    
    enum MenuDestination: Identifiable {
        case history
        case agent
        case localModels
        case mediaStudio
        case settings
        
        var id: Int { hashValue }
    }
    
    enum AttachmentSheetAction {
        case camera
        case photoLibrary
        case files
        case code
        case scanText
    }
    
    var body: some View {
        ZStack {
            OmniTheme.oledBlack.ignoresSafeArea()
            
            // Основная вертикальная компоновка: 1 верхний бар + лента + парящая капсула
            VStack(spacing: 0) {
                ChatTopBarView(
                    pillTitle: activeModelPillTitle,
                    pillIcon: activeModelPillIcon,
                    isLocalLoaded: llmService.isModelLoaded,
                    selectedMode: appState.selectedMode,
                    isMenuOpen: isShowingQuickMenu,
                    isModelPickerOpen: isShowingModelPicker,
                    onMenuTap: {
                        isInputFocused = false
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                            isShowingModelPicker = false
                            isShowingQuickMenu.toggle()
                        }
                    },
                    onModelPillTap: {
                        isInputFocused = false
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                            isShowingQuickMenu = false
                            isShowingModelPicker.toggle()
                        }
                    },
                    onNewChatTap: {
                        isInputFocused = false
                        closeOverlays()
                        appState.createNewChat()
                    }
                )
                
                if appState.isTemporary {
                    HStack {
                        Label("Временный чат · без памяти",systemImage:"eye.slash")
                        Spacer()
                        Button("Завершить") { appState.createNewChat() }
                    }.font(.caption).padding(.horizontal)
                } else if let item = appState.agent.notices.first(where: { $0.unread }) {
                    OmniInboxBanner(item: item)
                }
                // Лента сообщений или пустой OLED-экран с дышащим логотипом
                ScrollViewReader { proxy in
                    ZStack(alignment: .bottomTrailing) {
                        ScrollView {
                            if appState.currentMessages.isEmpty {
                                ChatEmptyStateView(
                                    userName: !appState.isTemporary && appState.agent.options.personal ? appState.userDisplayName : "",
                                    selectedMode: appState.selectedMode,
                                    loadedLocalModelName: llmService.loadedModelName,
                                    selectedCloudModel: appState.selectedTextModel,
                                    isWebSearchEnabled: appState.isWebSearchEnabled
                                )
                                .frame(maxWidth: .infinity)
                                .padding(.top, 56)
                                .padding(.bottom, 32)
                            } else {
                                LazyVStack(spacing: 18) {
                                    ForEach(appState.currentMessages) { message in
                                        MessageBubbleView(message: message)
                                            .id(message.id)
                                    }
                                    
                                    if appState.isSending, appState.streamingSessionID == appState.currentSessionID, let draftID = appState.streamingMessageID, !appState.streamingDraft.isEmpty {
                                        Text(verbatim: appState.streamingDraft)
                                            .font(.body)
                                            .foregroundStyle(.white)
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(12)
                                            .id(draftID)
                                    }
                                    if appState.isSending && appState.streamingSessionID == appState.currentSessionID {
                                        loadingIndicatorRow
                                            .id("loading_indicator")
                                    }
                                    Color.clear.frame(height: 1).id("chat_bottom")
                                }
                                .padding(.horizontal, 16)
                                .padding(.top, 12)
                                .padding(.bottom, 20)
                            }
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .onTapGesture {
                            isInputFocused = false
                        }
                        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { value in
                            if ChatScrollFollowPolicy.shouldPauseFollowing(
                                verticalTranslation: Double(value.translation.height),
                                horizontalTranslation: Double(value.translation.width)
                            ) {
                                followStream = false
                            }
                        })
                        .onChange(of: appState.streamingDraft) { _, draft in
                            guard !draft.isEmpty, followStream,
                                  appState.streamingSessionID == appState.currentSessionID else { return }
                            // The stream is already coalesced by the view model.
                            // Follow each presented batch without a second, slower throttle.
                            proxy.scrollTo("chat_bottom", anchor: .bottom)
                        }
                        .onChange(of: appState.currentMessages.count) { _, _ in
                            guard let lastMsg = appState.currentMessages.last else { return }
                            if lastMsg.role == .user {
                                // Start each answer at its beginning, not its growing tail.
                                followStream = false
                                withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo(lastMsg.id, anchor: .top) }
                            } else if followStream {
                                proxy.scrollTo("chat_bottom", anchor: .bottom)
                            }
                        }
                        .onChange(of: appState.currentSessionID) { _, _ in
                            followStream = !(appState.isSending && appState.streamingSessionID == appState.currentSessionID)
                            if let lastID = appState.currentMessages.last?.id {
                                proxy.scrollTo(lastID, anchor: .bottom)
                            }
                        }
                        
                        if !appState.currentMessages.isEmpty {
                            Button {
                                HapticSoundService.shared.tap()
                                followStream = true
                                withAnimation { proxy.scrollTo("chat_bottom", anchor: .bottom) }
                            } label: {
                                Image(systemName: "arrow.down")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white.opacity(0.88))
                                    .frame(width: 34, height: 34)
                                    .background(.ultraThinMaterial, in: Circle())
                                    .overlay(Circle().stroke(OmniTheme.strongBorder, lineWidth: 1))
                            }
                            .accessibilityLabel("Прокрутить вниз")
                            .padding(.trailing, 16)
                            .padding(.bottom, 10)
                        }
                    }
                }
                
                if appState.isSending, let id = appState.streamingSessionID, id != appState.currentSessionID {
                    HStack {
                        Button("К активному чату") {
                            if let active = appState.sessions.first(where: { $0.id == id }) { appState.selectChat(active) }
                        }
                        Spacer()
                        Button("Остановить ответ") { appState.cancelGeneration() }
                    }.font(.caption).padding(.horizontal)
                }
                if appState.importingFiles > 0 {
                    ProgressView("Чтение вложений…").font(.caption).controlSize(.small)
                }
                // Превью прикреплённых файлов над капсулой
                if !appState.pendingAttachments.isEmpty {
                    pendingAttachmentsStrip
                }
                
                if appState.codeChat == appState.currentSessionID {
                    HStack {
                        Button { isInputFocused = false; showCode = true } label:{
                            Label("Omni Code · проект",systemImage:"chevron.left.forwardslash.chevron.right")
                        }
                        Spacer()
                        Button { appState.codeChat = nil } label:{ Image(systemName:"xmark.circle.fill") }
                            .accessibilityLabel("Выйти из режима кода")
                    }.font(.caption.bold()).foregroundStyle(OmniTheme.neonCyan).padding(.horizontal,24)
                }
                AgentFeedbackBar()
                // Парящая капсула ввода v2.0
                ChatFloatingInputCapsule(
                    text: $appState.inputText,
                    isFocused: $isInputFocused,
                    isWebSearchEnabled: appState.isWebSearchEnabled,
                    isSending: appState.isSending && appState.streamingSessionID == appState.currentSessionID,
                    canSend: canSend && !appState.isSending && appState.importingFiles == 0,
                    voiceLevels: Array(repeating: 0.14, count: 5),
                    isVoiceActive: false,
                    onPlusTap: {
                        isInputFocused = false
                        isShowingAttachmentSheet = true
                    },
                    onSearchToggle: {
                        HapticSoundService.shared.select()
                        withAnimation(.easeInOut(duration: 0.2)) {
                            appState.isWebSearchEnabled.toggle()
                        }
                    },
                    onLiveVoiceTap: {
                        isInputFocused = false
                        HapticSoundService.shared.tap()
                        liveSessionID = appState.currentSessionID
                        isShowingLiveVoice = true
                    },
                    onSendTap: {
                        if appState.isSending { appState.cancelGeneration(); return }
                        isInputFocused = false
                        Task {
                            await appState.sendMessage()
                        }
                    }
                )
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .padding(.bottom, 8)
            }
            
            // Оверлей 1: Компактная карточка-меню (История / Модели / Студия / Настройки)
            if isShowingQuickMenu {
                CompactMainMenuOverlay(
                    sessionsCount: appState.sessions.count,
                    unread: appState.unreadAgentCount,
                    isLocalModelLoaded: llmService.isModelLoaded,
                    onSelect: { destination in
                        withAnimation(.easeOut(duration: 0.2)) {
                            isShowingQuickMenu = false
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                            if destination == .agent { appState.showActivity = true }
                            else { activeDestination = destination }
                        }
                    },
                    onDismiss: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            isShowingQuickMenu = false
                        }
                    }
                )
                .zIndex(20)
            }
            
            // Оверлей 2: Центральная карточка выбора режима и моделей
            if isShowingModelPicker {
                ModelSelectorOverlay(
                    appState: appState,
                    llmService: llmService,
                    onOpenLocalModels: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            isShowingModelPicker = false
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                            activeDestination = .localModels
                        }
                    },
                    onOpenSettings: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            isShowingModelPicker = false
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                            activeDestination = .settings
                        }
                    },
                    onDismiss: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            isShowingModelPicker = false
                        }
                    }
                )
                .zIndex(25)
            }
        }
        .onChange(of: appState.agentVisit) { _, _ in activeDestination = nil }
        .sheet(isPresented: $appState.showActivity) { OmniHubSheet() }
        .sheet(item: $appState.pendingReminder) { item in
            OmniReminderEditor(draft: item, fromChat: true, remote: item.online == true)
        }
        .sheet(item: $appState.pendingAnswerExport) { request in
            AnswerExportPicker(request: request)
                .environmentObject(appState)
        }
        // Шторки разделов меню
        .sheet(item: $activeDestination) { dest in
            Group {
                switch dest {
                case .agent:
                    OmniHubSheet()
                case .history:
                    ChatHistorySheet(appState: appState) {
                        activeDestination = nil
                    }
                case .localModels:
                    LocalModelsView()
                case .mediaStudio:
                    MediaStudioView()
                case .settings:
                    SettingsView()
                }
            }
            .preferredColorScheme(.dark)
            .environment(\.locale, appState.appLanguage.locale)
        }
        // Компактная шторка вложений (+)
        .sheet(isPresented:$showCode) { OmniCodeWorkspace() }
        .sheet(isPresented: $isShowingAttachmentSheet, onDismiss: {
            executePendingAttachmentAction()
        }) {
            ScrollView {
                AttachmentToolsSheet(
                    isWebSearchEnabled: $appState.isWebSearchEnabled,
                    tavilySearchDepth: $appState.tavilySearchDepth,
                    isLocalMode: appState.selectedMode == .local,
                    onAction: { action in
                        pendingAttachmentAction = action
                        isShowingAttachmentSheet = false
                    }
                ).padding(.bottom,16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .presentationDetents([.height(525), .large])
            .presentationDragIndicator(.visible)
            .presentationBackground(OmniTheme.graphiteCard)
            .preferredColorScheme(.dark)
            .environment(\.locale, appState.appLanguage.locale)
        }
        // Выбор фото из галереи
        .photosPicker(isPresented: $isShowingPhotoPicker, selection: $selectedPhotoItem, matching: .images)
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            let capturedSessionID = appState.currentSessionID
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   appState.currentSessionID == capturedSessionID {
                    appState.addImageAttachment(data: data)
                }
                selectedPhotoItem = nil
            }
        }
        // Камера iPhone
        .fullScreenCover(isPresented: $isShowingCamera) {
            CameraCaptureView { imageData in
                appState.addImageAttachment(data: imageData)
            }
            .ignoresSafeArea()
        }
        // Нативный сканер текста (VisionKit + Vision OCR)
        .fullScreenCover(isPresented: $isShowingTextScanner) {
            DocumentTextScannerView(
                onRecognized: { scannedText in
                    HapticSoundService.shared.success()
                    if appState.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        appState.inputText = scannedText
                    } else {
                        appState.inputText += "\n\n" + scannedText
                    }
                },
                onError: { err in
                    HapticSoundService.shared.error()
                    appState.chatAlertMessage = err
                }
            )
            .ignoresSafeArea()
        }
        // Полноэкранный голосовой Live-режим
        .fullScreenCover(isPresented: $isShowingLiveVoice) {
            LiveEngineSelectorView(
                activeModelTitle: activeModelPillTitle,
                localeIdentifier: appState.appLanguage.speechLocaleIdentifier,
                apiKey: appState.geminiApiKey,
                identity: appState.agent.options.identity,
                chatContext: appState.liveContextSnapshot(),
                onSendTranscript: { transcript in
                    await appState.sendVoiceMessage(transcript)
                },
                onSaveGoogleTurn: { input, output, model in
                    if let id = liveSessionID, id == appState.currentSessionID { appState.saveGoogleLiveTurn(input: input, output: output, model: model) }
                },
                onClose: {
                    isShowingLiveVoice = false
                }
            )
            .environment(\.locale, appState.appLanguage.locale)
        }
        .alert("Разбор ZIP", isPresented: Binding(get:{ appState.projectChoiceText != nil },set:{ visible in
            if !visible { Task { @MainActor in
                await Task.yield()
                if appState.projectChoiceText != nil && appState.projectChoice == nil {
                    appState.projectChoice = -1
                    appState.projectChoiceText = nil
                }
            } }
        })) {
            Button("Только первая часть") { appState.projectChoice = 0; appState.projectChoiceText = nil }
            Button("Выборочно по запросу модели") { appState.projectChoice = 1; appState.projectChoiceText = nil }
            Button("Все части") { appState.projectChoice = 2; appState.projectChoiceText = nil }
            Button("Отмена",role:.cancel) { appState.projectChoice = -1; appState.projectChoiceText = nil }
        } message: { Text(appState.projectChoiceText ?? "") }
        .alert("Подтвердить действие с изображением?", isPresented: Binding(
            get: { appState.imageRequestSummary != nil }, set: { visible in
                if !visible { Task { @MainActor in
                    await Task.yield()
                    if appState.imageRequestSummary != nil { appState.resolveImageRequest(false) }
                } }
            }
        )) {
            Button("Продолжить") { appState.resolveImageRequest(true) }
            Button("Отмена", role: .cancel) { appState.resolveImageRequest(false) }
        } message: { Text(appState.imageRequestSummary ?? "") }
        .alert("OmniMind AI", isPresented: Binding(
            get: { appState.chatAlertMessage != nil },
            set: { if !$0 { appState.chatAlertMessage = nil } }
        )) {
            Button("ОК", role: .cancel) { appState.chatAlertMessage = nil }
        } message: {
            Text(appState.chatAlertMessage ?? "")
        }
    }
    
    // MARK: - Вспомогательные вью и хелперы
    private var loadingIndicatorRow: some View {
        HStack(spacing: 10) {
            ProgressView()
                .tint(OmniTheme.neonCyan)
                .scaleEffect(0.85)
            Text(loadingStatusLabel)
                .font(.caption)
                .foregroundColor(.white.opacity(0.68))
                .lineLimit(2)
                .animation(.easeInOut(duration: 0.2), value: loadingStatusLabel)
            Spacer()
            if appState.sendingElapsedSeconds > 0 {
                Text((appState.streamingDraft.isEmpty ? "" : "Старт · ") + "\(appState.sendingElapsedSeconds) с")
                    .font(.caption2.monospacedDigit())
                    .foregroundColor(OmniTheme.neonCyan)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(OmniTheme.elevatedCard)
                    .overlay(Capsule().stroke(OmniTheme.subtleBorder, lineWidth: 1))
                    .clipShape(Capsule())
            }
        }
        .padding(.vertical, 6)
    }
    
    private var pendingAttachmentsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(appState.pendingAttachments) { attachment in
                    HStack(spacing: 6) {
                        Image(systemName: attachment.mimeType == "application/zip" ? "doc.zipper" : attachment.isImage ? "photo" : (attachment.isPDF ? "doc.richtext" : "doc.text"))
                            .foregroundColor(OmniTheme.neonCyan)
                        Text(attachment.fileName)
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.9))
                            .lineLimit(1)
                        Button {
                            appState.removeAttachment(attachment)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.white.opacity(0.5))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(OmniTheme.elevatedCard)
                    .overlay(Capsule().stroke(OmniTheme.subtleBorder, lineWidth: 1))
                    .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
    }
    
    private func closeOverlays() {
        withAnimation(.easeOut(duration: 0.18)) {
            isShowingQuickMenu = false
            isShowingModelPicker = false
        }
    }
    
    private func executePendingAttachmentAction() {
        guard let action = pendingAttachmentAction else { return }
        pendingAttachmentAction = nil
        
        switch action {
        case .camera:
            if CameraCaptureView.isAvailable {
                isShowingCamera = true
            } else {
                appState.chatAlertMessage = "Камера недоступна на этом устройстве."
            }
        case .photoLibrary:
            isShowingPhotoPicker = true
        case .files:
            let origin = appState.currentSessionID
            NativeDocumentPicker.present(
                contentTypes: [.zip, .pdf, .plainText, .sourceCode, .json, .xml, .commaSeparatedText, .data],
                asCopy: true,
                allowsMultipleSelection: true,
                delaySeconds: 0.12
            ) { urls in
                Task { @MainActor in
                    for url in urls {
                        guard origin == appState.currentSessionID else { return }
                        await appState.addFileAttachment(url: url)
                    }
                }
            }
        case .code:
            showCode = true
        case .scanText:
            if DocumentTextScannerView.isSupported {
                isShowingTextScanner = true
            } else {
                appState.chatAlertMessage = "Сканер документов не поддерживается на этом устройстве."
            }
        }
    }
    
    private var activeModelPillTitle: String {
        switch appState.selectedMode {
        case .local:
            if let loaded = llmService.loadedModelName {
                return ModelBrandFormatter.format(loaded).shortModelName
            }
            return "Локальный ИИ"
        case .cloud:
            if appState.agent.options.automatic { return appState.agent.options.display + " · Авто" }
            return ModelBrandFormatter.format(appState.selectedTextModel).shortModelName
        case .council:
            return "Консилиум"
        }
    }
    
    private var activeModelPillIcon: String {
        switch appState.selectedMode {
        case .local: return "cpu"
        case .cloud: return "sparkles"
        case .council: return "person.3.sequence.fill"
        }
    }
    
    private var loadingStatusLabel: String {
        if let customStatus = appState.councilStatusText, !customStatus.isEmpty {
            return customStatus
        }
        return appState.selectedMode == .council
            ? "Консилиум ИИ обсуждает задачу..."
            : "OmniMind AI думает..."
    }
    
    private var canSend: Bool {
        !appState.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !appState.pendingAttachments.isEmpty
    }
}

// MARK: - Единый компактный верхний бар (3 стеклянных элемента)
private struct ChatTopBarView: View {
    let pillTitle: String
    let pillIcon: String
    let isLocalLoaded: Bool
    let selectedMode: AIMode
    let isMenuOpen: Bool
    let isModelPickerOpen: Bool
    let onMenuTap: () -> Void
    let onModelPillTap: () -> Void
    let onNewChatTap: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            GlassCircleButton(
                systemName: isMenuOpen ? "xmark" : "line.3.horizontal",
                isHighlighted: isMenuOpen,
                action: onMenuTap
            )
            .accessibilityLabel("Меню")
            
            Spacer(minLength: 4)
            
            Button {
                HapticSoundService.shared.select()
                onModelPillTap()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: pillIcon)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(OmniTheme.neonHorizontalGradient)
                    
                    Text(pillTitle)
                        .font(OmniTheme.roundedDisplay(14, weight: .semibold))
                        .foregroundColor(.white.opacity(0.95))
                        .lineLimit(1)
                    
                    if selectedMode == .local {
                        Circle()
                            .fill(isLocalLoaded ? Color.green : Color.orange)
                            .frame(width: 6, height: 6)
                    }
                    
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.6))
                        .rotationEffect(.degrees(isModelPickerOpen ? 180 : 0))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(
                            isModelPickerOpen ? AnyShapeStyle(OmniTheme.subtleNeonBorder) : AnyShapeStyle(OmniTheme.subtleBorder),
                            lineWidth: 1
                        )
                )
            }
            .buttonStyle(.plain)
            
            Spacer(minLength: 4)
            
            GlassCircleButton(
                systemName: "square.and.pencil",
                action: onNewChatTap
            )
            .accessibilityLabel("Новый диалог")
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
    }
}

// MARK: - Пустой OLED-экран с дышащим логотипом и приветствием
private struct ChatEmptyStateView: View {
    @EnvironmentObject private var vm: AppViewModel
    let userName: String
    let selectedMode: AIMode
    let loadedLocalModelName: String?
    let selectedCloudModel: String
    let isWebSearchEnabled: Bool
    
    private var cleanName: String {
        userName.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    var body: some View {
        VStack(spacing: 18) {
            if vm.agent.options.personal && vm.agent.options.symbol != "sparkles" {
                OmniAvatar(symbol: vm.agent.options.symbol, size: 96)
            } else { OmniMindNeonLogoView(size: 106) }
            Text(vm.agent.options.display).font(.headline).foregroundStyle(OmniTheme.neonGradient)
            
            VStack(spacing: 8) {
                if cleanName.isEmpty {
                    Text("Привет. Чем займёмся?")
                        .font(OmniTheme.roundedDisplay(23, weight: .bold))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                } else {
                    Text("Привет, \(cleanName). Чем займёмся?")
                        .font(OmniTheme.roundedDisplay(23, weight: .bold))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                }
                
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 7, height: 7)
                    Text(modeSubtitle)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.62))
                        .lineLimit(1)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(OmniTheme.graphiteCard, in: Capsule())
                .overlay(Capsule().stroke(OmniTheme.subtleBorder, lineWidth: 1))
            }
            .padding(.horizontal, 24)
        }
    }
    
    private var statusDotColor: Color {
        switch selectedMode {
        case .local: return loadedLocalModelName != nil ? .green : .orange
        case .cloud: return OmniTheme.neonCyan
        case .council: return OmniTheme.neonViolet
        }
    }
    
    private var modeSubtitle: String {
        switch selectedMode {
        case .local:
            if loadedLocalModelName != nil {
                return isWebSearchEnabled ? "Локальная модель • Веб-поиск включён" : "Работает локально на iPhone"
            }
            return "Локальный режим • Загрузите модель в меню"
        case .cloud:
            if vm.agent.options.automatic { return "Автовыбор модели" }
            let modelName = ModelBrandFormatter.format(selectedCloudModel).shortModelName
            return isWebSearchEnabled
                ? "\(modelName) • Онлайн-поиск Tavily активен"
                : "\(modelName) • Облачный режим"
        case .council:
            return isWebSearchEnabled
                ? "Консилиум ИИ • 3 агента + поиск Tavily"
                : "Консилиум ИИ • 3 нейросети в связке"
        }
    }
}

// MARK: - Парящая капсула ввода снизу (2 ряда + неоновая обводка)
private struct ChatFloatingInputCapsule: View {
    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding
    let isWebSearchEnabled: Bool
    let isSending: Bool
    let canSend: Bool
    let voiceLevels: [CGFloat]
    let isVoiceActive: Bool
    let onPlusTap: () -> Void
    let onSearchToggle: () -> Void
    let onLiveVoiceTap: () -> Void
    let onSendTap: () -> Void
    
    var body: some View {
        VStack(spacing: 10) {
            TextField("Спроси о чём угодно...", text: $text, axis: .vertical)
                .font(.body)
                .foregroundColor(.white)
                .tint(OmniTheme.neonCyan)
                .lineLimit(1...5)
                .focused(isFocused)
                .padding(.horizontal, 6)
                .padding(.top, 2)
            
            HStack(spacing: 8) {
                // Кнопка «+» (Камера, Фото, Файлы, Сканер текста, Tavily)
                Button {
                    HapticSoundService.shared.tap()
                    onPlusTap()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white.opacity(0.9))
                        .frame(width: 34, height: 34)
                        .background(OmniTheme.elevatedCard, in: Circle())
                        .overlay(Circle().stroke(OmniTheme.subtleBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Прикрепить файл")
                
                // Кнопка-глобус Поиск (Tavily)
                Button(action: onSearchToggle) {
                    HStack(spacing: 5) {
                        Image(systemName: "globe")
                            .font(.system(size: 13, weight: .semibold))
                        Text("Поиск")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(isWebSearchEnabled ? AnyShapeStyle(OmniTheme.neonHorizontalGradient) : AnyShapeStyle(Color.white.opacity(0.62)))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(
                        isWebSearchEnabled ? OmniTheme.neonCyan.opacity(0.14) : OmniTheme.elevatedCard,
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .stroke(
                                isWebSearchEnabled ? OmniTheme.neonCyan.opacity(0.55) : OmniTheme.subtleBorder,
                                lineWidth: 1
                            )
                    )
                }
                .buttonStyle(.plain)
                
                Spacer(minLength: 4)
                
                // Кнопка голосовой волны (Live-режим)
                Button(action: onLiveVoiceTap) {
                    VoiceWaveformView(
                        levels: Array(voiceLevels.prefix(5)),
                        isActive: isVoiceActive,
                        barWidth: 2.5,
                        maxHeight: 15,
                        spacing: 2.2
                    )
                    .frame(width: 36, height: 34)
                    .background(OmniTheme.elevatedCard, in: Circle())
                    .overlay(
                        Circle()
                            .stroke(
                                isVoiceActive ? AnyShapeStyle(OmniTheme.subtleNeonBorder) : AnyShapeStyle(OmniTheme.subtleBorder),
                                lineWidth: 1
                            )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Голосовой Live-режим")
                
                // Круглая кнопка «Отправить»
                Button(action: onSendTap) {
                    Group {
                        if isSending {
                            Image(systemName: "stop.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(canSend ? .white : .white.opacity(0.35))
                        }
                    }
                    .frame(width: 36, height: 34)
                    .background(
                        canSend && !isSending
                            ? AnyShapeStyle(OmniTheme.neonGradient)
                            : AnyShapeStyle(OmniTheme.elevatedCard),
                        in: Circle()
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canSend && !isSending)
                .accessibilityLabel(isSending ? Text("Остановить генерацию") : Text("Отправить сообщение"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(OmniTheme.graphiteCard.opacity(0.95))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .stroke(OmniTheme.subtleNeonBorder, lineWidth: 1.1)
        )
        .shadow(color: OmniTheme.neonIndigo.opacity(0.18), radius: 16, y: 4)
    }
}

// MARK: - Компактная карточка-меню из кнопки-гамбургера
private struct CompactMainMenuOverlay: View {
    let sessionsCount: Int
    let unread: Int
    let isLocalModelLoaded: Bool
    let onSelect: (ChatView.MenuDestination) -> Void
    let onDismiss: () -> Void
    
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
            
            VStack(alignment: .leading, spacing: 4) {
                menuRow(
                    title: "История чатов",
                    icon: "bubble.left.and.bubble.right.fill",
                    tint: OmniTheme.neonCyan,
                    badge: "\(sessionsCount)"
                ) {
                    onSelect(.history)
                }
                
                Divider().background(OmniTheme.subtleBorder)
                
                menuRow(title: "Мой агент", icon: "sparkles", tint: OmniTheme.neonCyan,
                        badge: unread > 0 ? String(unread) : nil) { onSelect(.agent) }
                Divider().background(OmniTheme.subtleBorder)
                menuRow(
                    title: "Локальные модели",
                    icon: "cpu.fill",
                    tint: isLocalModelLoaded ? .green : .orange,
                    badge: isLocalModelLoaded ? "ON" : nil
                ) {
                    onSelect(.localModels)
                }
                
                Divider().background(OmniTheme.subtleBorder)
                
                menuRow(
                    title: "Медиа-студия",
                    icon: "wand.and.stars",
                    tint: OmniTheme.neonViolet,
                    badge: nil
                ) {
                    onSelect(.mediaStudio)
                }
                
                Divider().background(OmniTheme.subtleBorder)
                
                menuRow(
                    title: "Настройки",
                    icon: "slider.horizontal.3",
                    tint: .white.opacity(0.85),
                    badge: nil
                ) {
                    onSelect(.settings)
                }
            }
            .padding(10)
            .frame(width: 256)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(OmniTheme.graphiteCard.opacity(0.86))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(OmniTheme.strongBorder, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.65), radius: 22, y: 10)
            .padding(.top, 56)
            .padding(.leading, 16)
            .transition(.scale(scale: 0.92, anchor: .topLeading).combined(with: .opacity))
        }
    }
    
    private func menuRow(
        title: LocalizedStringKey,
        icon: String,
        tint: Color,
        badge: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            HapticSoundService.shared.select()
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.white)
                
                Spacer()
                
                if let badge {
                    Text(badge)
                        .font(.caption2.bold())
                        .foregroundColor(tint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(tint.opacity(0.15), in: Capsule())
                }
                
                Image(systemName: "chevron.right")
                    .font(.caption2.bold())
                    .foregroundColor(.white.opacity(0.35))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Центральная карточка выбора режима и моделей (по тапу на пилюлю)
private struct ModelSelectorOverlay: View {
    @ObservedObject var appState: AppViewModel
    @ObservedObject var llmService: LocalLLMService
    let onOpenLocalModels: () -> Void
    let onOpenSettings: () -> Void
    let onDismiss: () -> Void
    
    @State private var localFiles: [String] = []
    @State private var loadingFile: String? = nil
    @State private var localError: String? = nil
    @State private var cloudVendor: String? = nil
    @State private var modelSearch = ""
    @State private var cloudTier = 0
    @State private var cloudProvider = "Все"
    
    var body: some View {
        ZStack {
            Color.black.opacity(0.68)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)
            
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Режим и модель")
                        .font(OmniTheme.roundedDisplay(17, weight: .bold))
                        .foregroundColor(.white)
                    Spacer()
                    Button {
                        HapticSoundService.shared.tap()
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.bold())
                            .foregroundColor(.white.opacity(0.7))
                            .frame(width: 28, height: 28)
                            .background(OmniTheme.elevatedCard, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                
                // 3 главных режима
                HStack(spacing: 8) {
                    ForEach(AIMode.allCases) { mode in
                        let isSelected = appState.selectedMode == mode
                        Button {
                            HapticSoundService.shared.select()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                appState.selectedMode = mode
                                cloudVendor = nil
                                modelSearch = ""
                            }
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: mode.icon)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(isSelected ? AnyShapeStyle(OmniTheme.neonGradient) : AnyShapeStyle(Color.white.opacity(0.65)))
                                Text(shortModeTitle(mode))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(isSelected ? .white : .white.opacity(0.65))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(isSelected ? OmniTheme.elevatedCard : OmniTheme.oledBlack.opacity(0.5))
                            .cornerRadius(14)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(
                                        isSelected ? AnyShapeStyle(OmniTheme.subtleNeonBorder) : AnyShapeStyle(OmniTheme.subtleBorder),
                                        lineWidth: isSelected ? 1.2 : 1
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                
                Divider().background(OmniTheme.subtleBorder)
                
                // Контекстный список моделей выбранного режима
                switch appState.selectedMode {
                case .local:
                    localModelsSection
                case .cloud:
                    cloudModelsSection
                case .council:
                    councilSection
                }
            }
            .padding(18)
            .frame(maxWidth: 350)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(OmniTheme.graphiteCard)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(OmniTheme.subtleNeonBorder, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.75), radius: 28, y: 12)
            .padding(.horizontal, 20)
            .transition(.scale(scale: 0.94).combined(with: .opacity))
        }
        .onAppear {
            if appState.selectedMode == .local { localFiles = llmService.runnableFiles() }
        }
        .onChange(of: appState.selectedMode) { _, mode in
            if mode == .local { localFiles = llmService.runnableFiles() }
        }
    }
    
    private var localModelsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if localFiles.isEmpty {
                Text("На устройстве пока нет скачанных моделей GGUF.")
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.6))
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(localFiles, id: \.self) { file in
                            let isActive = llmService.loadedModelName == file
                            Button {
                                guard !isActive, loadingFile == nil else { return }
                                loadLocalFile(file)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: isActive ? "checkmark.circle.fill" : "cpu")
                                        .foregroundColor(isActive ? .green : OmniTheme.neonCyan)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(ModelBrandFormatter.format(file).shortModelName)
                                            .font(.caption.weight(.semibold))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Text(llmService.fileSizeLabel(for: file))
                                            .font(.caption2)
                                            .foregroundColor(.white.opacity(0.5))
                                    }
                                    Spacer()
                                    if loadingFile == file {
                                        ProgressView().scaleEffect(0.75).tint(OmniTheme.neonCyan)
                                    }
                                }
                                .padding(10)
                                .background(isActive ? Color.green.opacity(0.12) : OmniTheme.elevatedCard)
                                .cornerRadius(12)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 165)
            }
            
            if let localError {
                Text(localError)
                    .font(.caption2)
                    .foregroundColor(.red)
                    .lineLimit(3)
            }
            
            Button(action: onOpenLocalModels) {
                HStack {
                    Label("Каталог и управление моделями", systemImage: "arrow.down.circle")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                }
                .foregroundStyle(OmniTheme.neonHorizontalGradient)
                .padding(.top, 4)
            }
            .buttonStyle(.plain)
        }
    }
    
    private var cloudVendorGroups: [String: [String]] {
        let base = appState.cloudModelGroups(tier: cloudTier)
        let query = modelSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty || cloudProvider != "Все" else { return base }
        return base.reduce(into: [:]) { result, group in
            let matches = group.value.filter { id in
                let brand = ModelBrandFormatter.format(id)
                return (cloudProvider == "Все" || appState.modelProvider(id) == cloudProvider) && (query.isEmpty || brand.shortModelName.localizedCaseInsensitiveContains(query) || group.key.localizedCaseInsensitiveContains(query) || id.localizedCaseInsensitiveContains(query))
            }
            if !matches.isEmpty { result[group.key] = matches }
        }
    }
    private var cloudModelsSection: some View {
        let groups = cloudVendorGroups
        return VStack(alignment: .leading, spacing: 8) {
            if let vendor = cloudVendor {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { cloudVendor = nil }
                } label: {
                    HStack {
                        Image(systemName: "chevron.left")
                        Text("Производители")
                        Spacer()
                        Text(vendor).foregroundStyle(.white)
                    }.font(.caption.weight(.semibold)).foregroundStyle(OmniTheme.neonCyan).padding(.vertical, 6)
                }.buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Поиск модели", text: $modelSearch).font(.caption).foregroundStyle(.white).autocorrectionDisabled()
                if !modelSearch.isEmpty {
                    Button { modelSearch = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
                }
            }.padding(9).background(OmniTheme.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
            Picker("Поставщик", selection: $cloudProvider) {
                ForEach(["Все", "AnyModel", "OpenRouter", "Google"], id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.segmented).onChange(of: cloudProvider) { _, _ in cloudVendor = nil }
            Picker("Тариф", selection: $cloudTier) {
                Text("Все").tag(0); Text("Бесплатные").tag(1); Text("Premium").tag(2)
            }.pickerStyle(.segmented)
            .onChange(of: cloudTier) { _, _ in cloudVendor = nil }
            Text("Загружено: \(appState.loadedChatModels.count) · доступно: \(appState.chatTextModels.count)")
                .font(.caption2).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing: 6) {
                    if !appState.isChatModelAvailable(appState.selectedTextModel) {
                        Label("Выбранная модель недоступна — выберите другую", systemImage: "exclamationmark.triangle")
                            .font(.caption2).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let vendor = cloudVendor {
                        ForEach(groups[vendor] ?? [], id: \.self) { cloudModelRow($0) }
                        if (groups[vendor] ?? []).isEmpty { Text("Нет подходящих моделей").font(.caption).foregroundStyle(.secondary) }
                    } else {
                        ForEach(groups.keys.sorted(), id: \.self) { vendor in
                            if let models = groups[vendor], let first = models.first {
                                Button {
                                    HapticSoundService.shared.select()
                                    cloudVendor = vendor
                                } label: {
                                    HStack(spacing: 10) {
                                        ModelBrandIcon(model: first, size: 30)
                                        Text(vendor).font(.caption.weight(.semibold)).foregroundStyle(.white)
                                        Spacer()
                                        Text("\(models.count)").font(.caption2).foregroundStyle(.secondary)
                                        if models.contains(appState.selectedTextModel) { Image(systemName: "checkmark.circle.fill").foregroundStyle(OmniTheme.neonCyan) }
                                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                                    }.padding(9).background(OmniTheme.elevatedCard, in: RoundedRectangle(cornerRadius: 12))
                                }.buttonStyle(.plain)
                            }
                        }
                        if groups.isEmpty { Text("Нет подходящих моделей").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            .id(cloudVendor ?? "__vendors__")
            .frame(maxHeight: 270)
            Button(action: onOpenSettings) {
                HStack {
                    Label("Все модели и API-ключи", systemImage: "slider.horizontal.3").font(.caption.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption2)
                }.foregroundStyle(OmniTheme.neonHorizontalGradient).padding(.top, 2)
            }.buttonStyle(.plain)
        }
    }

    private func cloudModelRow(_ model: String) -> some View {
        let isSelected = !appState.agent.options.automatic && appState.selectedTextModel == model
        let brand = ModelBrandFormatter.format(model)
        return Button {
            HapticSoundService.shared.select()
            appState.agent.options.automatic = false
            appState.selectedTextModel = model
            appState.saveSettings()
            onDismiss()
        } label: {
            HStack(spacing: 10) {
                ModelBrandIcon(model: model, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(appState.releaseCatalog.labels[model] ?? brand.shortModelName).font(.caption.weight(.semibold)).foregroundColor(.white).lineLimit(2)
                    if appState.releaseCatalog.showPriceNotes, let info = appState.releaseCatalog.priceNotes[model] {
                        Text("Справочно · " + info).font(.caption2).foregroundStyle(.secondary)
                    }
                    Text(appState.modelProvider(model) + " · " + appState.modelCapabilitiesLabel(model)).font(.caption2).foregroundStyle(.secondary)
                    Text(AnyModelCatalog.rawID(model)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Text(appState.modelTariffLabel(model)).font(.caption2).foregroundStyle(brand.isFreeTier ? Color.mint : Color.secondary)
                if isSelected { Image(systemName: "checkmark.circle.fill").foregroundColor(OmniTheme.neonCyan) }
            }
            .padding(10)
            .background(isSelected ? OmniTheme.neonCyan.opacity(0.14) : OmniTheme.elevatedCard, in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
    }

    private var councilSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            councilRow(role: "🏛 Архитектор", model: appState.councilArchitectModel)
            councilRow(role: "🔍 Критик", model: appState.councilCriticModel)
            councilRow(role: "⚡️ Синтезатор", model: appState.councilSynthesizerModel)
            
            HStack(spacing: 8) {
                Button {
                    HapticSoundService.shared.select()
                    appState.applyFreeCouncilPreset()
                } label: {
                    Text("Бесплатный ($0)")
                        .font(.caption2.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.green.opacity(0.16), in: RoundedRectangle(cornerRadius: 10))
                        .foregroundColor(.green)
                }
                .buttonStyle(.plain)
                
                Button(action: onOpenSettings) {
                    Text("Настроить состав")
                        .font(.caption2.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(OmniTheme.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
                        .foregroundColor(OmniTheme.neonCyan)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
        }
    }
    
    private func councilRow(role: String, model: String) -> some View {
        HStack {
            Text(role)
                .font(.caption)
                .foregroundColor(.white.opacity(0.65))
            Spacer()
            Text(ModelBrandFormatter.format(model).shortModelName + " · " + appState.modelProvider(model))
                .font(.caption.weight(.semibold))
                .foregroundColor(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(OmniTheme.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
    }
    
    private func shortModeTitle(_ mode: AIMode) -> LocalizedStringKey {
        switch mode {
        case .local: return "Локально"
        case .cloud: return "Облако"
        case .council: return "Консилиум"
        }
    }
    
    private func loadLocalFile(_ file: String) {
        loadingFile = file
        localError = nil
        Task {
            do {
                try await llmService.loadModel(fileName: file)
                HapticSoundService.shared.success()
                loadingFile = nil
                onDismiss()
            } catch {
                HapticSoundService.shared.error()
                localError = error.localizedDescription
                loadingFile = nil
            }
        }
    }
}

// MARK: - Компактная шторка вложений (+) с плитками Камера/Фото/Файлы, Сканером и Tavily
private struct AttachmentToolsSheet: View {
    @Binding var isWebSearchEnabled: Bool
    @Binding var tavilySearchDepth: TavilySearchDepth
    let isLocalMode: Bool
    let onAction: (ChatView.AttachmentSheetAction) -> Void
    
    var body: some View {
        VStack(spacing: 16) {
            // 3 плитки: Камера, Фото, Файлы
            HStack(spacing: 12) {
                tileButton(title: "Камера", icon: "camera.fill", tint: OmniTheme.neonCyan) {
                    onAction(.camera)
                }
                tileButton(title: "Фото", icon: "photo.on.rectangle.angled", tint: OmniTheme.neonIndigo) {
                    onAction(.photoLibrary)
                }
                tileButton(title: "Файлы", icon: "doc.fill", tint: OmniTheme.neonViolet) {
                    onAction(.files)
                }
            }
            
            Button { onAction(.code) } label:{
                HStack(spacing:12) {
                    Image(systemName:"chevron.left.forwardslash.chevron.right").foregroundStyle(OmniTheme.neonHorizontalGradient)
                        .frame(width:34,height:34).background(.cyan.opacity(0.12),in:RoundedRectangle(cornerRadius:10))
                    VStack(alignment:.leading,spacing:2) {
                        Text("Omni Code").font(.subheadline.bold())
                        Text("Исходники, версии и запуск веб-проектов").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName:"chevron.right").font(.caption)
                }.padding(12).oledCard(cornerRadius:16,elevated:true)
            }.buttonStyle(.plain)
            // Строка «Сканировать текст» (Vision OCR)
            Button {
                HapticSoundService.shared.tap()
                onAction(.scanText)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "doc.text.viewfinder")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(OmniTheme.neonHorizontalGradient)
                        .frame(width: 34, height: 34)
                        .background(OmniTheme.neonCyan.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Сканировать текст")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.white)
                        Text("Распознать текст с камеры и вставить в запрос")
                            .font(.caption2)
                            .foregroundColor(.white.opacity(0.55))
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.4))
                }
                .padding(12)
                .oledCard(cornerRadius: 16, elevated: true)
            }
            .buttonStyle(.plain)
            
            if !isLocalMode {
                Text("Для генерации изображения прямо в облачном чате: /image описание. Используется выбранная модель медиастудии и её тариф.")
                    .font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            // Блок живого поиска Tavily
            VStack(spacing: 10) {
                Toggle(isOn: $isWebSearchEnabled) {
                    HStack(spacing: 10) {
                        Image(systemName: "globe")
                            .foregroundColor(isWebSearchEnabled ? OmniTheme.neonCyan : .white.opacity(0.5))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Живой поиск (Tavily)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.white)
                            Text("До \(tavilySearchDepth.sourceLimit) источников · \(tavilySearchDepth.maxCredits) кредитов")
                                .font(.caption2)
                                .foregroundColor(.white.opacity(0.52))
                        }
                    }
                }
                .tint(OmniTheme.neonCyan)
                if isWebSearchEnabled {
                    Picker("Глубина", selection: $tavilySearchDepth) {
                        ForEach(TavilySearchDepth.allCases) { depth in Text(depth.shortLabel).tag(depth) }
                    }.pickerStyle(.segmented)
                    Text(tavilySearchDepth.title + " · до \(tavilySearchDepth.queryLimit) запросов").font(.caption2).foregroundStyle(.secondary)
                    if tavilySearchDepth == .deep || tavilySearchDepth == .research {
                        Text("В облачном режиме — один дополнительный запрос к выбранной модели для уточнения поиска (по её тарифу).").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(12)
            .oledCard(cornerRadius: 16, elevated: true)
            
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 20)
    }
    
    private func tileButton(title: LocalizedStringKey, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button {
            HapticSoundService.shared.tap()
            action()
        } label: {
            VStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(tint)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white.opacity(0.92))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .oledCard(cornerRadius: 18, elevated: true)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Шторка со списком всех диалогов (OLED)
struct ChatHistorySheet: View {
    @ObservedObject var appState: AppViewModel
    let onClose: () -> Void
    
    @State private var keyword = ""
    @State private var archived = false
    @State private var folder = ""
    @State private var editedFolder = ""
    @State private var moving: UUID?
    @State private var metadata = [String:String]()
    private var storageKey: String { appState.organizationKey }
    private func key(_ id: UUID, _ property: String) -> String { id.uuidString + property }
    private func value(_ id: UUID, _ property: String) -> String { metadata[key(id,property)] ?? "" }
    private func set(_ id: UUID, _ property: String, _ newValue: String) {
        metadata[key(id,property)] = newValue.isEmpty ? nil : newValue
        UserDefaults.standard.set(metadata, forKey:storageKey)
    }
    private var folders: [String] {
        Array(Set(appState.sessions.map { value($0.id,"folder") }.filter { !$0.isEmpty })).sorted()
    }
    private var groups: [(name:String, chats:[ChatSession])] {
        let q = keyword.trimmingCharacters(in:.whitespacesAndNewlines)
        let rows = appState.persistentSessions.filter { session in
            (archived == (value(session.id,"archive") == "1")) &&
            (folder.isEmpty || folder == value(session.id,"folder")) &&
            (q.isEmpty || session.title.localizedCaseInsensitiveContains(q) ||
             session.messages.contains { $0.content.localizedCaseInsensitiveContains(q) })
        }.sorted { $0.updatedAt > $1.updatedAt }
        let cal = Calendar.current
        let grouped = Dictionary(grouping: rows) { session -> Int in
            if value(session.id,"pin") == "1" { return 0 }
            if cal.isDateInToday(session.updatedAt) { return 1 }
            if cal.isDateInYesterday(session.updatedAt) { return 2 }
            return 3
        }
        let titles = ["Закреплённые","Сегодня","Вчера","Ранее"]
        return titles.indices.compactMap { i in grouped[i].map { (titles[i],$0) } }
    }
    private func row(_ session: ChatSession) -> some View {
        let pinned = value(session.id,"pin") == "1"
        return Button {
            HapticSoundService.shared.select()
            appState.selectChat(session)
            onClose()
        } label: {
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text(session.title).font(.headline).foregroundStyle(.white).lineLimit(1)
                    let group = value(session.id,"folder")
                    Text((group.isEmpty ? "" : group + " · ") + "\(session.messages.count) сообщ. · " + session.updatedAt.formatted(date:.abbreviated,time:.shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if session.id == appState.currentSessionID {
                    Image(systemName:"checkmark.circle.fill").foregroundStyle(OmniTheme.neonCyan)
                }
            }
        }
        .listRowBackground(OmniTheme.graphiteCard)
        .contextMenu {
            Button(pinned ? "Открепить" : "Закрепить") { set(session.id,"pin",pinned ? "" : "1") }
            Button("Переместить в папку…") { editedFolder = value(session.id,"folder"); moving = session.id }
            Button(archived ? "Вернуть из архива" : "В архив") { set(session.id,"archive",archived ? "" : "1") }
        }
        .swipeActions(allowsFullSwipe:false) {
            Button("Удалить",role:.destructive) {
                for property in ["pin","archive","folder"] { set(session.id, property, "") }
                appState.deleteChat(session)
            }
            Button(archived ? "Вернуть" : "В архив") { set(session.id,"archive",archived ? "" : "1") }.tint(.indigo)
        }
    }
    var body: some View {
        NavigationStack {
            List {
                Picker("Диалоги",selection:$archived) {
                    Text("Чаты").tag(false)
                    Text("Архив").tag(true)
                }.pickerStyle(.segmented)
                if !folders.isEmpty || !folder.isEmpty {
                    Picker("Папка",selection:$folder) {
                        Text("Все").tag("")
                        ForEach(folders,id:\.self) { Text($0).tag($0) }
                    }
                }
                ForEach(groups,id:\.name) { group in
                    Section(group.name) { ForEach(group.chats) { session in row(session) } }
                }
            }
            .searchable(text:$keyword,prompt:"Название или текст сообщения")
            .onChange(of:storageKey,initial:true) { _, key in
                metadata = UserDefaults.standard.dictionary(forKey:key) as? [String:String] ?? [:]
                moving = nil; folder = ""; keyword = ""
            }
            .alert("Папка на устройстве",isPresented:Binding(get:{ moving != nil },set:{ if !$0 { moving = nil } })) {
                TextField("Оставь пустым для удаления из папки",text:$editedFolder)
                Button("Сохранить") {
                    if let id = moving { set(id,"folder",String(editedFolder.trimmingCharacters(in:.whitespacesAndNewlines).prefix(60))) }
                    moving = nil; folder = ""
                }
                Button("Отмена",role:.cancel) { moving = nil }
            }
            .scrollContentBackground(.hidden)
            .background(OmniTheme.oledBlack.ignoresSafeArea())
            .navigationTitle("История диалогов")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Закрыть", action: onClose)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        appState.createTemporaryChat()
                        onClose()
                    } label: { Label("Временный чат",systemImage:"eye.slash") }
                    .disabled(appState.isSending || appState.isTemporary)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        appState.createNewChat()
                        onClose()
                    } label: {
                        Label("Новый чат", systemImage: "plus")
                    }
                }
            }
        }
    }
}

// MARK: - Компактный фирменный бейдж модели и компании
struct ModelBrandBadgeView: View {
    let rawModelIdentifier: String
    var isCouncilFinal: Bool = false
    
    private var info: ModelBrandInfo {
        ModelBrandFormatter.format(rawModelIdentifier)
    }
    
    var body: some View {
        HStack(spacing: 6) {
            ModelBrandIcon(model: rawModelIdentifier, size: 22)
            
            Text(info.fullDisplayName)
                .font(.caption2.weight(.semibold))
                .foregroundColor(.white.opacity(0.75))
                .lineLimit(1)
            
            if isCouncilFinal {
                Text("Консилиум")
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(OmniTheme.neonViolet.opacity(0.20))
                    .foregroundColor(OmniTheme.neonViolet)
                    .clipShape(Capsule())
            }
        }
    }
}

// MARK: - Карточка сгенерированного офисного файла с ShareLink (OLED)
struct GeneratedDocumentCardView: View {
    let document: GeneratedDocument
    
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: document.format.iconSystemName)
                .font(.title3)
                .foregroundColor(.white)
                .frame(width: 38, height: 38)
                .background(document.format.tintColor)
                .cornerRadius(10)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(document.displayTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                
                HStack(spacing: 6) {
                    Text(document.format.shortBadge)
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(document.format.tintColor.opacity(0.2))
                        .foregroundColor(document.format.tintColor)
                        .cornerRadius(4)
                    
                    Text(document.formattedSize)
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.55))
                }
            }
            
            Spacer(minLength: 4)
            
            if document.fileExists {
                ShareLink(item: document.fileURL) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(8)
                        .background(document.format.tintColor)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Поделиться файлом \(document.displayTitle)")
            } else {
                Text("Удалён")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .padding(11)
        .background(OmniTheme.graphiteCard)
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(document.format.tintColor.opacity(0.38), lineWidth: 1)
        )
    }
}

// MARK: - Сообщения v2.0: пузыри пользователя справа, чистые ответы ИИ слева без пузыря
struct MessageBubbleView: View {
    @EnvironmentObject var appState: AppViewModel
    @ObservedObject private var voiceService = VoiceLiveService.shared
    let message: ChatMessage
    
    @State private var showFragment = false
    @State private var fragment = ""
    @State private var isShowingThoughts = false
    @State private var isCopied = false
    @State private var isSpeakingThis = false
    
    var isUser: Bool {
        message.role == .user
    }
    
    var body: some View {
        if isUser {
            userMessageView
        } else {
            assistantMessageView
                .sheet(isPresented:$showFragment) {
                    NavigationStack {
                        TextSelectionView(text:message.content,selection:$fragment)
                            .padding().navigationTitle("Выдели фрагмент").navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement:.cancellationAction) { Button("Закрыть") { showFragment = false } }
                                ToolbarItem(placement:.confirmationAction) {
                                    Menu("Экспорт") {
                                        ForEach(ExportFileFormat.allCases.filter { $0 != .zip }) { format in
                                            Button(format.displayName) {
                                                showFragment = false
                                                exportAndShare(format:format, excerpt:fragment)
                                            }
                                        }
                                    }.disabled(fragment.isEmpty)
                                }
                            }
                    }
                }
        }
    }
    
    private var userMessageView: some View {
        HStack {
            Spacer(minLength: 44)
            
            VStack(alignment: .trailing, spacing: 8) {
                if let attachments = message.attachments, !attachments.isEmpty {
                    attachmentsStack(attachments)
                }
                
                MarkdownMessageBodyView(rawText: message.content, isUser: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.14, green: 0.20, blue: 0.38),
                        Color(red: 0.13, green: 0.13, blue: 0.26)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(OmniTheme.subtleNeonBorder, lineWidth: 0.9)
            )
        }
    }
    
    private var assistantMessageView: some View {
        VStack(alignment: .leading, spacing: 10) {
            if message.agentName != nil {
                HStack(spacing: 7) {
                    OmniAvatar(symbol: appState.agent.options.avatar, size: 22)
                    Text(appState.agent.options.display).font(.subheadline.bold()).lineLimit(1)
                    if !(message.consiliumThoughts?.isEmpty ?? true) {
                        Text("Консилиум").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }

            if message.recalledChats != nil { OmniSourceButton(message:message) }
            if let attachments = message.attachments, !attachments.isEmpty {
                attachmentsStack(attachments)
            }
            
            MarkdownMessageBodyView(rawText: message.content, isUser: false, sources: message.sources ?? [])
            
            if let docs = message.generatedDocuments, !docs.isEmpty {
                VStack(spacing: 6) {
                    ForEach(docs) { doc in
                        GeneratedDocumentCardView(document: doc)
                    }
                }
                .padding(.top, 2)
            }
            
            if let thoughts = message.consiliumThoughts, !thoughts.isEmpty {
                councilThoughtsSection(thoughts)
            }
            
            if let sources = message.sources, !sources.isEmpty {
                sourcesSection(sources)
            }
            
            // Аккуратная строка действий под ответом ИИ
            HStack(spacing: 12) {
                Button {
                    HapticSoundService.shared.tap()
                    UIPasteboard.general.string = message.content
                    isCopied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        isCopied = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                        Text(isCopied ? "Скопировано" : "Копировать")
                    }
                    .font(.caption2)
                    .foregroundColor(isCopied ? .green : .white.opacity(0.5))
                }
                .buttonStyle(.plain)
                
                Menu {
                    ForEach(ExportFileFormat.allCases.filter { $0 != .zip }) { format in
                        Button {
                            exportAndShare(format: format)
                        } label: {
                            Label(format.displayName, systemImage: format.iconSystemName)
                        }
                    }
                    Divider()
                    Button("Выделить фрагмент…") { fragment = ""; showFragment = true }
                    Menu("Весь чат · только текст") {
                        ForEach(ExportFileFormat.allCases.filter { $0 == .docx || $0 == .pdf }) { f in
                            Button(f.displayName) {
                                let transcript = appState.currentMessages.map { turn in
                                    let name = turn.role == .user ? "Вы" : (turn.agentName ?? "Омни")
                                    return "## " + name + "\n\n" + turn.content
                                }.joined(separator:"\n\n")
                                exportAndShare(format:f,excerpt: "# " + appState.currentSessionTitle + "\n\n" + transcript)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.up")
                        Text("Экспорт")
                    }
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.5))
                }
                
                Button {
                    HapticSoundService.shared.tap()
                    if isSpeakingThis && voiceService.isSpeaking {
                        voiceService.stopSpeaking()
                        isSpeakingThis = false
                    } else {
                        isSpeakingThis = true
                        voiceService.speak(message.content, localeIdentifier: appState.appLanguage.speechLocaleIdentifier) {
                            isSpeakingThis = false
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isSpeakingThis && voiceService.isSpeaking ? "stop.circle" : "speaker.wave.2")
                        Text(isSpeakingThis && voiceService.isSpeaking ? "Стоп" : "Озвучить")
                    }
                    .font(.caption2)
                    .foregroundColor(isSpeakingThis && voiceService.isSpeaking ? OmniTheme.neonCyan : .white.opacity(0.5))
                }
                .buttonStyle(.plain)
                Menu {
                    if let model = message.agentName {
                        Text("Модель · " + ModelBrandFormatter.format(model).fullDisplayName)
                        Divider()
                    }
                    Button("Подготовить повтор вопроса") { appState.repeatQuestion(before:message) }
                    Menu("Подготовить для другой модели") {
                        ForEach(appState.chatTextModels,id:\.self) { id in
                            Button(ModelBrandFormatter.format(id).shortModelName + " · " + appState.modelTariffLabel(id)) {
                                appState.repeatQuestion(before:message,model:id)
                            }
                        }
                    }
                } label: {
                    Image(systemName:"ellipsis.circle").foregroundStyle(.secondary)
                }.disabled(appState.isSending).accessibilityLabel("Модель и повтор вопроса")
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    @ViewBuilder
    private func attachmentsStack(_ attachments: [ChatAttachment]) -> some View {
        ForEach(attachments) { att in
            if att.mimeType == "application/zip" && attachments.contains(where:{ $0.mimeType == OmniCode.changesType }) {
                EmptyView()
            } else if OmniCode.isOutput(att) {
                CodeFileCard(file:att,messageID:message.id)
            } else if att.isImage {
                ChatHistoryPhoto(file:att, showsActions:!isUser)
                    .frame(maxWidth: isUser ? 230 : .infinity)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: att.isPDF ? "doc.richtext.fill" : "doc.text.fill")
                        .foregroundColor(OmniTheme.neonCyan)
                    Text(att.fileName)
                        .font(.caption)
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
                .padding(8)
                .background(Color.white.opacity(0.08))
                .cornerRadius(9)
            }
        }
    }
    
    private func councilThoughtsSection(_ thoughts: [ConsiliumAgentThought]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                HapticSoundService.shared.tap()
                withAnimation(.easeInOut(duration: 0.22)) {
                    isShowingThoughts.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.3.sequence.fill")
                        .font(.caption2)
                    Text(isShowingThoughts ? "Скрыть ход Консилиума" : "Показать ход Консилиума (\(thoughts.count))")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Image(systemName: isShowingThoughts ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                }
                .foregroundColor(OmniTheme.neonViolet)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(OmniTheme.neonViolet.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(OmniTheme.neonViolet.opacity(0.28), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            
            if isShowingThoughts {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(thoughts) { step in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(step.roleTitle)
                                    .font(.caption.bold())
                                    .foregroundColor(.white)
                                Spacer()
                                ModelBrandBadgeView(rawModelIdentifier: step.modelId)
                            }
                            Divider().background(OmniTheme.subtleBorder)
                            MarkdownMessageBodyView(rawText: step.content, isUser: false, compactFont: true)
                        }
                        .padding(12)
                        .oledCard(cornerRadius: 12)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
    
    private func sourcesSection(_ sources: [SearchSource]) -> some View {
        let cited = sources.filter { $0.cited == true }
        let other = sources.filter { $0.cited != true }
        return VStack(alignment: .leading, spacing: 8) {
            if !cited.isEmpty {
                DisclosureGroup("Указанные в ответе (\(cited.count))") {
                    VStack(alignment: .leading, spacing: 8) { ForEach(cited) { sourceRow($0) } }.padding(.top, 6)
                }
            }
            if !other.isEmpty {
                DisclosureGroup("Найденные, без ссылки в ответе (\(other.count))") {
                    VStack(alignment: .leading, spacing: 8) { ForEach(other) { sourceRow($0) } }.padding(.top, 6)
                }
            }
        }.font(.caption).tint(OmniTheme.neonCyan).frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder private func sourceRow(_ src: SearchSource) -> some View {
        if let url = URL(string: src.url), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            Link(destination: url) {
                HStack(alignment: .top, spacing: 8) {
                    Text(src.citationIndex.map { "[\($0)]" } ?? "↗").foregroundStyle(OmniTheme.neonCyan)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(src.title).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Text(url.host ?? src.url).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        if let raw = src.publishedDate, let date = SearchQueryPolicy.displayDate(raw) { Text(date).foregroundStyle(.secondary) }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    private func exportAndShare(format: ExportFileFormat, excerpt: String? = nil) {
        Task {
            guard let doc = await appState.exportMessage(message, format: format, excerpt: excerpt) else { return }
            NativeShareSheet.present(url: doc.fileURL, delaySeconds: 0.25)
        }
    }
}

// MARK: - Многострочная Markdown-таблица с горизонтальным скроллом (OLED)
private struct MarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]
    let renderCell: (String) -> AttributedString
    
    private var columnWidths: [CGFloat] {
        headers.enumerated().map { colIdx, header in
            var maxLineChars = longestLineLength(in: header)
            for row in rows where colIdx < row.count {
                maxLineChars = max(maxLineChars, longestLineLength(in: row[colIdx]))
            }
            let estimated = CGFloat(maxLineChars) * 7.2 + 24
            return min(max(estimated, 110), 235)
        }
    }
    
    var body: some View {
        let widths = columnWidths
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 0) {
                headerRow(widths: widths)
                Divider().background(OmniTheme.strongBorder)
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    dataRow(rowIdx: rowIdx, row: row, widths: widths)
                    if rowIdx < rows.count - 1 {
                        Divider().background(OmniTheme.subtleBorder)
                    }
                }
            }
            .background(OmniTheme.graphiteCard)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(OmniTheme.subtleBorder, lineWidth: 1)
            )
        }
    }
    
    private func headerRow(widths: [CGFloat]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(headers.enumerated()), id: \.offset) { idx, header in
                MathTextView(source: header, fontSize: 13, markdown: renderCell)
                    .font(.caption.bold())
                    .foregroundColor(.white)
                    .lineLimit(nil)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .frame(width: widths[idx], alignment: .topLeading)
                    
                    .overlay(alignment: .trailing) {
                        if idx < headers.count - 1 {
                            Rectangle()
                                .fill(OmniTheme.subtleBorder)
                                .frame(width: 0.75)
                        }
                    }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(OmniTheme.neonCyan.opacity(0.14))
    }
    
    private func dataRow(rowIdx: Int, row: [String], widths: [CGFloat]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(0..<headers.count, id: \.self) { colIdx in
                let cellValue = colIdx < row.count ? row[colIdx] : ""
                MathTextView(source: cellValue, fontSize: 13, markdown: renderCell)
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.88))
                    .lineLimit(nil)
                    .multilineTextAlignment(.leading)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .frame(width: widths[colIdx], alignment: .topLeading)
                    
                    .overlay(alignment: .trailing) {
                        if colIdx < headers.count - 1 {
                            Rectangle()
                                .fill(OmniTheme.subtleBorder)
                                .frame(width: 0.75)
                        }
                    }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(rowIdx % 2 == 1 ? OmniTheme.elevatedCard.opacity(0.75) : Color.clear)
    }
    
    private func longestLineLength(in text: String) -> Int {
        text.components(separatedBy: .newlines).map(\.count).max() ?? text.count
    }
}

// MARK: - Рендеринг текста с защитой блоков кода и Markdown-таблицами
struct MarkdownMessageBodyView: View {
    let rawText: String
    let isUser: Bool
    var compactFont: Bool = false
    var sources: [SearchSource] = []
    
    private enum ContentBlock: Identifiable {
        case text(id: Int, content: String)
        case code(id: Int, language: String, code: String)
        case table(id: Int, headers: [String], rows: [[String]])
        
        var id: Int {
            switch self {
            case .text(let id, _): return id
            case .code(let id, _, _): return id
            case .table(let id, _, _): return id
            }
        }
    }
    
    private var blocks: [ContentBlock] {
        let lines = (isUser ? rawText : MarkdownTextPolicy.prepareMessage(rawText))
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        
        var result: [ContentBlock] = []
        var textBuffer: [String] = []
        var tableBuffer: [String] = []
        var codeBuffer: [String] = []
        var codeLanguage = ""
        var insideCodeFence = false
        var blockIndex = 0
        
        func flushText() {
            let joined = textBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                result.append(.text(id: blockIndex, content: joined))
                blockIndex += 1
            }
            textBuffer.removeAll()
        }
        
        func flushTable() {
            if let parsed = parseMarkdownTable(tableBuffer) {
                result.append(.table(id: blockIndex, headers: parsed.headers, rows: parsed.rows))
                blockIndex += 1
            } else {
                textBuffer.append(contentsOf: tableBuffer)
            }
            tableBuffer.removeAll()
        }
        
        func flushCode() {
            let codeText = codeBuffer.joined(separator: "\n")
            result.append(.code(id: blockIndex, language: codeLanguage, code: codeText))
            blockIndex += 1
            codeBuffer.removeAll()
            codeLanguage = ""
        }
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            
            if trimmed.hasPrefix("```") {
                if insideCodeFence {
                    insideCodeFence = false
                    flushCode()
                } else {
                    if !tableBuffer.isEmpty { flushTable() }
                    if !textBuffer.isEmpty { flushText() }
                    insideCodeFence = true
                    codeLanguage = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                }
                continue
            }
            
            if insideCodeFence {
                codeBuffer.append(line)
                continue
            }
            
            let pipeCount = countUnescapedPipes(in: trimmed)
            let isTableStart = trimmed.hasPrefix("|") && pipeCount >= 2
            
            if !tableBuffer.isEmpty {
                if isTableStart {
                    tableBuffer.append(trimmed)
                } else if !trimmed.isEmpty,
                          !trimmed.hasPrefix("#"),
                          let lastLine = tableBuffer.last,
                          !isRowClosed(lastLine, expectedPipes: countUnescapedPipes(in: tableBuffer[0])) {
                    tableBuffer[tableBuffer.count - 1] = lastLine + "<br>" + trimmed
                } else {
                    flushTable()
                    textBuffer.append(line)
                }
            } else if isTableStart {
                if !textBuffer.isEmpty { flushText() }
                tableBuffer.append(trimmed)
            } else {
                textBuffer.append(line)
            }
        }
        
        if insideCodeFence { flushCode() }
        if !tableBuffer.isEmpty { flushTable() }
        if !textBuffer.isEmpty { flushText() }
        
        return result
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(blocks) { block in
                switch block {
                case .text(_, let content):
                    MathTextView(source: content, fontSize: compactFont ? 15 : 17, markdown: attributedMarkdown)
                        .font(compactFont ? .subheadline : .body)
                        .lineSpacing(2)
                        .textSelection(.enabled)
                        .foregroundColor(.white.opacity(isUser ? 0.98 : 0.92))
                        .fixedSize(horizontal: false, vertical: true)
                    
                case .code(_, let language, let code):
                    CodeBlockCardView(language: language, code: code)
                    
                case .table(_, let headers, let rows):
                    MarkdownTableView(
                        headers: headers,
                        rows: rows,
                        renderCell: attributedMarkdown
                    )
                    .padding(.vertical, 8)
                }
            }
        }
    }
    
    private func countUnescapedPipes(in line: String) -> Int {
        var count = 0
        var prevBackslash = false
        for ch in line {
            if ch == "|" && !prevBackslash { count += 1 }
            prevBackslash = (ch == "\\")
        }
        return count
    }
    
    private func isRowClosed(_ line: String, expectedPipes: Int) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasSuffix("|") && !trimmed.hasSuffix("\\|") && countUnescapedPipes(in: trimmed) >= expectedPipes
    }
    
    private func attributedMarkdown(for source: String) -> AttributedString {
        let linked = CitationMarkup.link(source, sources: sources.map { ($0.citationIndex ?? -1, $0.url) })
        let normalized = MarkdownTextPolicy.normalizeInlineMarkup(linked)
        let processedLines = normalized.components(separatedBy: .newlines).map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("### ") {
                return "**\(trimmed.dropFirst(4))**"
            } else if trimmed.hasPrefix("## ") {
                return "**\(trimmed.dropFirst(3))**"
            } else if trimmed.hasPrefix("# ") {
                return "**\(trimmed.dropFirst(2))**"
            }
            return line
        }.joined(separator: "\n")
        
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if var attributed = try? AttributedString(markdown: MarkdownTextPolicy.protectBoundarySpaces(processedLines), options: options) {
            if let first = processedLines.first, first.isWhitespace, attributed.characters.first?.isWhitespace != true {
                attributed = AttributedString(String(processedLines.prefix(while: { $0.isWhitespace }))) + attributed
            }
            if let last = processedLines.last, last.isWhitespace, attributed.characters.last?.isWhitespace != true {
                attributed += AttributedString(String(processedLines.reversed().prefix(while: { $0.isWhitespace }).reversed()))
            }
            var result = MarkdownTextPolicy.restoreParsedSpaces(attributed, source: processedLines)
            let links = result.runs.compactMap { run -> Range<AttributedString.Index>? in
                guard run.link != nil else { return nil }
                let label = String(result.characters[run.range])
                return label.count <= 2 && Int(label) != nil ? run.range : nil
            }
            for range in links.reversed() {
                result[range].swiftUI.font = Font.caption2.bold()
                result[range].swiftUI.baselineOffset = 5
            }
            return result
        }
        return AttributedString(processedLines)
    }
    
    private func stripCitationsOutsideInlineCode(_ input: String) -> String {
        let segments = input.components(separatedBy: "`")
        return segments.enumerated().map { index, segment in
            if index % 2 == 1 {
                return segment
            }
            return segment.replacingOccurrences(
                of: #"(?<=\s|^)\[\d+(?:\s*,\s*\d+)*\]"#,
                with: "",
                options: .regularExpression
            )
        }.joined(separator: "`")
    }
    
    private func parseMarkdownTable(_ lines: [String]) -> (headers: [String], rows: [[String]])? {
        guard lines.count >= 3 else { return nil }
        
        func splitRow(_ row: String) -> [String] {
            var trimmed = row.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("|") { trimmed.removeFirst() }
            if trimmed.hasSuffix("|") && !trimmed.hasSuffix("\\|") { trimmed.removeLast() }
            
            var cells: [String] = []
            var current = ""
            var prevBackslash = false
            for ch in trimmed {
                if ch == "|" && !prevBackslash {
                    cells.append(normalizeCellBreaks(current))
                    current = ""
                } else {
                    if prevBackslash && ch == "|" {
                        if current.last == "\\" { current.removeLast() }
                    }
                    current.append(ch)
                }
                prevBackslash = (ch == "\\")
            }
            cells.append(normalizeCellBreaks(current))
            return cells
        }
        
        func normalizeCellBreaks(_ cell: String) -> String {
            let replaced = cell.replacingOccurrences(
                of: #"<br\s*/?>"#,
                with: "\n",
                options: [.regularExpression, .caseInsensitive]
            )
            return replaced
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .joined(separator: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        
        let headers = splitRow(lines[0])
        guard !headers.isEmpty else { return nil }
        
        let separatorCells = splitRow(lines[1])
        let isSeparator = !separatorCells.isEmpty && separatorCells.allSatisfy { cell in
            let stripped = cell.replacingOccurrences(of: ":", with: "")
                .replacingOccurrences(of: "-", with: "")
                .trimmingCharacters(in: .whitespaces)
            return stripped.isEmpty && cell.contains("-")
        }
        guard isSeparator else { return nil }
        
        var rows: [[String]] = []
        for i in 2..<lines.count {
            let cells = splitRow(lines[i])
            if !cells.isEmpty {
                rows.append(cells)
            }
        }
        
        return rows.isEmpty ? nil : (headers, rows)
    }
}

// MARK: - Карточка блока программного кода (OLED)
struct CodeBlockCardView: View {
    let language: String
    let code: String
    @State private var copied = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language)
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.white.opacity(0.6))
                Spacer()
                Button {
                    HapticSoundService.shared.tap()
                    UIPasteboard.general.string = code
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copied = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        Text(copied ? "Скопировано" : "Копировать")
                    }
                    .font(.caption2)
                    .foregroundColor(copied ? .green : OmniTheme.neonCyan)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(OmniTheme.elevatedCard)
            
            Divider().background(OmniTheme.subtleBorder)
            
            ScrollView(.horizontal, showsIndicators: true) {
                CodeText(source:code).padding(12)
            }
            if !code.isEmpty {
                Divider()
                CodeBlockTools(language:language,code:code)
            }
        }
        .background(OmniTheme.graphiteCard)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(OmniTheme.subtleBorder, lineWidth: 1)
        )
    }
}


private struct AnswerExportPicker: View {
    @EnvironmentObject private var appState: AppViewModel
    let request: AnswerExport
    @State private var query = ""

    var body: some View {
        let allowed = Set(request.candidates)
        let answers = appState.currentMessages.filter { allowed.contains($0.id) }
        return NavigationStack {
            List {
                ForEach(Array(answers.enumerated()), id: \.element.id) { index, message in
                    if query.isEmpty || message.content.localizedCaseInsensitiveContains(query) {
                        Button {
                            Task { await appState.selectAnswerForExport(request, messageID: message.id) }
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Ответ №\(index + 1)  ·  \(message.timestamp.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                                Text(String(message.content.prefix(300))).lineLimit(4)
                                    .multilineTextAlignment(.leading).foregroundStyle(.primary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Поиск по тексту ответа")
            .navigationTitle("Выбрать ответ для \(request.format.shortBadge)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { appState.pendingAnswerExport = nil }
                }
            }
        }
    }
}

private struct TextSelectionView: UIViewRepresentable {
    let text: String
    @Binding var selection: String
    final class Coordinator: NSObject, UITextViewDelegate {
        var selection: Binding<String>
        init(_ value: Binding<String>) { selection = value }
        func textViewDidChangeSelection(_ textView: UITextView) {
            guard let range = textView.selectedTextRange else { selection.wrappedValue = ""; return }
            selection.wrappedValue = textView.text(in:range) ?? ""
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator($selection) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false; view.isSelectable = true
        view.font = .preferredFont(forTextStyle:.body); view.adjustsFontForContentSizeCategory = true
        view.text = text; view.delegate = context.coordinator
        return view
    }
    func updateUIView(_ uiView:UITextView, context:Context) {}
}

private struct AgentFeedbackBar: View {
    @EnvironmentObject private var vm: AppViewModel
    var body: some View {
        VStack(spacing: 4) {
            if let question = vm.agentQuestion, question.chat == vm.currentSessionID {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Уточняем напоминание").bold()
                        Text(question.line).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button("Изменить") { vm.inputText = question.line; vm.agentQuestion = nil }
                    Button { vm.agentQuestion = nil } label: { Image(systemName:"xmark.circle") }.accessibilityLabel("Отмена")
                }.padding(.horizontal,16)
            }
            if let toast = vm.agentToast {
                HStack(spacing: 8) {
                    Image(systemName: toast.undo == nil ? "sparkles" : "bell").foregroundStyle(OmniTheme.neonCyan)
                    Text(toast.message).lineLimit(3).multilineTextAlignment(.leading)
                    if let id = toast.undo {
                        Button("Отменить") { vm.undoReminder(id) }.tint(OmniTheme.neonCyan)
                    }
                }
                .padding(.horizontal,14).padding(.vertical,8)
                .background(.thinMaterial,in:RoundedRectangle(cornerRadius:16))
                .padding(.horizontal,12)
                .transition(.opacity.combined(with:.move(edge:.bottom)))
            }
        }.font(.footnote).animation(.easeOut(duration:0.18),value:vm.agentToast?.id)
    }
}
