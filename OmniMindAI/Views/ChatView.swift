import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct ChatView: View {
    @EnvironmentObject var appState: AppViewModel
    
    @State private var isShowingHistory = false
    @State private var isShowingPhotoPicker = false
    @State private var isShowingFileImporter = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @FocusState private var isInputFocused: Bool
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Переключатель режимов (Локальный / Gemini Cloud / Консилиум)
                Picker("Режим ИИ", selection: $appState.selectedMode) {
                    ForEach(AIMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.top, 8)
                
                // Тумблер живого поиска Tavily + выбор глубины 1x / 2x (только для облачного режима)
                if appState.selectedMode == .cloud {
                    HStack(spacing: 10) {
                        Toggle(isOn: $appState.isWebSearchEnabled) {
                            Label("Живой поиск (Tavily)", systemImage: "globe")
                                .font(.subheadline)
                        }
                        
                        if appState.isWebSearchEnabled {
                            Picker("Глубина поиска", selection: $appState.tavilySearchDepth) {
                                ForEach(TavilySearchDepth.allCases) { depth in
                                    Text(depth.shortLabel).tag(depth)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 92)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                }
                
                Divider()
                
                // Лента сообщений текущего диалога
                ScrollViewReader { proxy in
                    ZStack(alignment: .bottomTrailing) {
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                if appState.currentMessages.isEmpty {
                                    emptyStateView
                                } else {
                                    ForEach(appState.currentMessages) { message in
                                        MessageBubbleView(message: message)
                                            .id(message.id)
                                    }
                                }
                                
                                if appState.isSending {
                                    HStack(spacing: 8) {
                                        ProgressView()
                                        Text(appState.selectedMode == .council ? "Консилиум ИИ обсуждает задачу..." : "OmniMind AI думает...")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                        Spacer()
                                    }
                                    .padding(.horizontal)
                                    .id("loading_indicator")
                                }
                            }
                            .padding()
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .onTapGesture {
                            isInputFocused = false
                        }
                        .onChange(of: appState.currentMessages.count) { _, _ in
                            guard let lastMsg = appState.currentMessages.last else { return }
                            withAnimation(.easeOut(duration: 0.25)) {
                                if lastMsg.role == .user {
                                    // При отправке вопроса прокручиваем вниз к индикатору ожидания
                                    proxy.scrollTo(lastMsg.id, anchor: .bottom)
                                } else {
                                    // При ответе ИИ ставим фокус на НАЧАЛО ответа, чтобы читать сверху вниз
                                    proxy.scrollTo(lastMsg.id, anchor: .top)
                                }
                            }
                        }
                        
                        // Кнопка быстрого перехода в самый низ диалога
                        if !appState.currentMessages.isEmpty {
                            Button {
                                if let lastID = appState.currentMessages.last?.id {
                                    withAnimation {
                                        proxy.scrollTo(lastID, anchor: .bottom)
                                    }
                                }
                            } label: {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.secondary, Color(.systemBackground))
                                    .shadow(radius: 2)
                            }
                            .padding(.trailing, 14)
                            .padding(.bottom, 10)
                        }
                    }
                }
                
                // Превью прикреплённых файлов перед отправкой
                if !appState.pendingAttachments.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(appState.pendingAttachments) { attachment in
                                HStack(spacing: 6) {
                                    Image(systemName: attachment.isImage ? "photo" : (attachment.isPDF ? "doc.richtext" : "doc.text"))
                                        .foregroundColor(.blue)
                                    Text(attachment.fileName)
                                        .font(.caption)
                                        .lineLimit(1)
                                    Button {
                                        appState.removeAttachment(attachment)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundColor(.secondary)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color(.secondarySystemBackground))
                                .cornerRadius(12)
                            }
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 6)
                    }
                    .background(Color(.systemBackground))
                }
                
                Divider()
                
                // Нижняя панель ввода с кнопкой вложений
                HStack(alignment: .bottom, spacing: 10) {
                    Menu {
                        Button {
                            isShowingPhotoPicker = true
                        } label: {
                            Label("Фото из галереи", systemImage: "photo.on.rectangle")
                        }
                        
                        Button {
                            isShowingFileImporter = true
                        } label: {
                            Label("PDF или файл (код, текст)", systemImage: "doc.badge.plus")
                        }
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 28))
                            .foregroundColor(.blue)
                    }
                    .padding(.bottom, 4)
                    
                    TextField("Спроси о чём угодно...", text: $appState.inputText, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(1...5)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color(.secondarySystemBackground))
                        .cornerRadius(18)
                        .focused($isInputFocused)
                    
                    Button {
                        isInputFocused = false
                        Task {
                            await appState.sendMessage()
                        }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 30))
                            .foregroundColor(canSend ? .blue : .gray)
                    }
                    .disabled(!canSend || appState.isSending)
                    .padding(.bottom, 3)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.systemBackground))
            }
            .navigationTitle(appState.currentSessionTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isInputFocused = false
                        isShowingHistory = true
                    } label: {
                        Image(systemName: "line.3.horizontal")
                            .font(.title3)
                    }
                }
                
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isInputFocused = false
                        appState.createNewChat()
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.title3)
                    }
                }
            }
            .sheet(isPresented: $isShowingHistory) {
                ChatHistorySheet(appState: appState, isPresented: $isShowingHistory)
            }
            .photosPicker(isPresented: $isShowingPhotoPicker, selection: $selectedPhotoItem, matching: .images)
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        appState.addImageAttachment(data: data)
                    }
                    selectedPhotoItem = nil
                }
            }
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.pdf, .text, .sourceCode, .json, .xml, .data, .item],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    for url in urls {
                        appState.addFileAttachment(url: url)
                    }
                }
            }
        }
    }
    
    private var canSend: Bool {
        !appState.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !appState.pendingAttachments.isEmpty
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 60)
            Image(systemName: "sparkles")
                .font(.system(size: 44))
                .foregroundColor(.blue)
            Text("OmniMind AI готов к работе")
                .font(.headline)
            Text("Задай вопрос, прикрепи фото, PDF или файл с кодом через «+», либо открой историю диалогов через «≡».")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
    }
}

// MARK: - Шторка со списком всех диалогов
struct ChatHistorySheet: View {
    @ObservedObject var appState: AppViewModel
    @Binding var isPresented: Bool
    
    var body: some View {
        NavigationStack {
            List {
                ForEach(appState.sessions) { session in
                    Button {
                        appState.selectChat(session)
                        isPresented = false
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(session.title)
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                                
                                Text("\(session.messages.count) сообщ. • \(session.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if session.id == appState.currentSessionID {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.blue)
                            }
                        }
                    }
                }
                .onDelete { indexSet in
                    for idx in indexSet {
                        appState.deleteChat(appState.sessions[idx])
                    }
                }
            }
            .navigationTitle("История диалогов")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Закрыть") {
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        appState.createNewChat()
                        isPresented = false
                    } label: {
                        Label("Новый чат", systemImage: "plus")
                    }
                }
            }
        }
    }
}

// MARK: - Пузырь сообщения в чате
struct MessageBubbleView: View {
    let message: ChatMessage
    
    var isUser: Bool {
        message.role == .user
    }
    
    /// Очищает цифровые сноски вида [1], [2, 4] и парсит Markdown
    private var formattedContent: AttributedString {
        var text = message.content
        if !isUser {
            // Убираем сырые сноски источников вроде [1] или [2, 3], если модель всё же их вставила
            text = text.replacingOccurrences(
                of: #"\s*\[\d+(?:\s*,\s*\d+)*\]"#,
                with: "",
                options: .regularExpression
            )
        }
        
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace
        )
        if let attributed = try? AttributedString(markdown: text, options: options) {
            return attributed
        }
        return AttributedString(text)
    }
    
    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 40) }
            
            VStack(alignment: isUser ? .trailing : .leading, spacing: 6) {
                if let agent = message.agentName, !isUser {
                    Text(agent)
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .foregroundColor(.blue)
                }
                
                if let attachments = message.attachments, !attachments.isEmpty {
                    ForEach(attachments) { att in
                        if att.isImage, let base64 = att.base64Data,
                           let data = Data(base64Encoded: base64),
                           let uiImage = UIImage(data: data) {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFit()
                                .frame(maxHeight: 180)
                                .cornerRadius(12)
                        } else {
                            HStack(spacing: 6) {
                                Image(systemName: att.isPDF ? "doc.richtext.fill" : "doc.text.fill")
                                Text(att.fileName)
                                    .font(.caption)
                                    .lineLimit(1)
                            }
                            .padding(8)
                            .background(Color.black.opacity(0.15))
                            .cornerRadius(8)
                        }
                    }
                }
                
                Text(formattedContent)
                    .font(.body)
                    .textSelection(.enabled)
                    .foregroundColor(isUser ? .white : .primary)
                
                if let sources = message.sources, !sources.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Источники:")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        ForEach(sources.prefix(3)) { src in
                            if let url = URL(string: src.url) {
                                Link("🔗 \(src.title)", destination: url)
                                    .font(.caption2)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(12)
            .background(isUser ? Color.blue : Color(.secondarySystemBackground))
            .cornerRadius(16)
            
            if !isUser { Spacer(minLength: 40) }
        }
    }
}
