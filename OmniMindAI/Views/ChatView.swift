import SwiftUI
import UIKit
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
                
                // Тумблер живого поиска Tavily (для всех режимов, с выбором 1x/2x в облаке и Консилиуме)
                HStack(spacing: 10) {
                    Toggle(isOn: $appState.isWebSearchEnabled) {
                        HStack(spacing: 6) {
                            Image(systemName: "globe")
                                .foregroundColor(appState.isWebSearchEnabled ? .blue : .secondary)
                            Text(appState.selectedMode == .local ? "Поиск в сети (Tavily • 1x)" : "Живой поиск (Tavily)")
                                .font(.subheadline)
                        }
                    }
                    
                    if appState.isWebSearchEnabled && appState.selectedMode != .local {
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
                                    HStack(spacing: 10) {
                                        ProgressView()
                                            .scaleEffect(0.85)
                                        Text(loadingStatusLabel)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .animation(.easeInOut(duration: 0.2), value: loadingStatusLabel)
                                        Spacer()
                                    }
                                    .padding(.horizontal)
                                    .padding(.vertical, 4)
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
                                    proxy.scrollTo(lastMsg.id, anchor: .bottom)
                                } else {
                                    proxy.scrollTo(lastMsg.id, anchor: .top)
                                }
                            }
                        }
                        .onChange(of: appState.currentSessionID) { _, _ in
                            if let lastID = appState.currentMessages.last?.id {
                                proxy.scrollTo(lastID, anchor: .bottom)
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
                            .accessibilityLabel("Прокрутить вниз")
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
                    .accessibilityLabel("Прикрепить файл")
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
                    .accessibilityLabel("Отправить сообщение")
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
                    .accessibilityLabel("История диалогов")
                }
                
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isInputFocused = false
                        appState.createNewChat()
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.title3)
                    }
                    .accessibilityLabel("Новый диалог")
                }
            }
            .sheet(isPresented: $isShowingHistory) {
                ChatHistorySheet(appState: appState, isPresented: $isShowingHistory)
            }
            .photosPicker(isPresented: $isShowingPhotoPicker, selection:$selectedPhotoItem, matching: .images)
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
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.pdf, .plainText, .sourceCode, .json, .xml],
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
                    let sessionsToDelete = indexSet.compactMap { idx in
                        appState.sessions.indices.contains(idx) ? appState.sessions[idx] : nil
                    }
                    for session in sessionsToDelete {
                        appState.deleteChat(session)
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

// MARK: - Компактный фирменный бейдж модели и компании
struct ModelBrandBadgeView: View {
    let rawModelIdentifier: String
    var isCouncilFinal: Bool = false
    
    private var info: ModelBrandInfo {
        ModelBrandFormatter.format(rawModelIdentifier)
    }
    
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: info.iconSystemName)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(info.brandColor == .primary ? Color(.systemBackground) : .white)
                .frame(width: 18, height: 18)
                .background(info.brandColor)
                .clipShape(Circle())
            
            Text(info.fullDisplayName)
                .font(.caption2)
                .fontWeight(.semibold)
                .foregroundColor(.primary)
                .lineLimit(1)
            
            if isCouncilFinal {
                Text("Консилиум")
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.purple.opacity(0.16))
                    .foregroundColor(.purple)
                    .clipShape(Capsule())
            }
        }
    }
}

// MARK: - Пузырь сообщения в чате
struct MessageBubbleView: View {
    let message: ChatMessage
    @State private var isShowingThoughts = false
    @State private var isCopied = false
    
    var isUser: Bool {
        message.role == .user
    }
    
    var body: some View {
        HStack {
            if isUser { Spacer(minLength: 40) }
            
            VStack(alignment: isUser ? .trailing : .leading, spacing: 8) {
                if !isUser {
                    HStack {
                        if let agent = message.agentName {
                            let hasThoughts = !(message.consiliumThoughts?.isEmpty ?? true)
                            ModelBrandBadgeView(rawModelIdentifier: agent, isCouncilFinal: hasThoughts)
                        }
                        Spacer()
                        Button {
                            UIPasteboard.general.string = message.content
                            isCopied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                isCopied = false
                            }
                        } label: {
                            Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                                .font(.caption2)
                                .foregroundColor(isCopied ? .green : .secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Скопировать ответ")
                    }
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
                
                MarkdownMessageBodyView(rawText: message.content, isUser: isUser)
                
                // Сворачиваемый ход рассуждений Консилиума (Архитектор и Критик)
                if let thoughts = message.consiliumThoughts, !thoughts.isEmpty, !isUser {
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                isShowingThoughts.toggle()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "person.3.sequence.fill")
                                    .font(.caption2)
                                Text(isShowingThoughts ? "Скрыть ход Консилиума" : "Показать ход Консилиума (\(thoughts.count))")
                                    .font(.caption)
                                    .fontWeight(.medium)
                                Spacer()
                                Image(systemName: isShowingThoughts ? "chevron.up" : "chevron.down")
                                    .font(.caption2)
                            }
                            .foregroundColor(.purple)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.purple.opacity(0.10))
                            .cornerRadius(10)
                        }
                        .buttonStyle(.plain)
                        
                        if isShowingThoughts {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(thoughts) { step in
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack {
                                            Text(step.roleTitle)
                                                .font(.caption)
                                                .fontWeight(.bold)
                                                .foregroundColor(.primary)
                                            Spacer()
                                            ModelBrandBadgeView(rawModelIdentifier: step.modelId)
                                        }
                                        
                                        Divider()
                                        
                                        MarkdownMessageBodyView(rawText: step.content, isUser: false, compactFont: true)
                                    }
                                    .padding(10)
                                    .background(Color(.tertiarySystemBackground))
                                    .cornerRadius(10)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(Color.purple.opacity(0.2), lineWidth: 1)
                                    )
                                }
                            }
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(.top, 2)
                }
                
                if let sources = message.sources, !sources.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Источники:")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        ForEach(sources.prefix(5)) { src in
                            if let url = URL(string: src.url),
                               let scheme = url.scheme?.lowercased(),
                               scheme == "http" || scheme == "https" {
                                Link("🔗 \(src.title)", destination: url)
                                    .font(.caption2)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(12)
            .background(isUser ? Color.blue : Color(.secondarySystemBackground))
            .cornerRadius(16)
            
            if !isUser { Spacer(minLength: 28) }
        }
    }
}

// MARK: - Рендеринг текста с защитой блоков кода (```) и поддержкой Markdown-таблиц
struct MarkdownMessageBodyView: View {
    let rawText: String
    let isUser: Bool
    var compactFont: Bool = false
    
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
        let lines = rawText.components(separatedBy: .newlines)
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
            
            // Отслеживаем блоки кода ```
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
            
            let isTableLine = trimmed.hasPrefix("|") && trimmed.filter({ $0 == "|" }).count >= 2
            if isTableLine {
                if !textBuffer.isEmpty { flushText() }
                tableBuffer.append(trimmed)
            } else {
                if !tableBuffer.isEmpty { flushTable() }
                textBuffer.append(line)
            }
        }
        
        if insideCodeFence { flushCode() }
        if !tableBuffer.isEmpty { flushTable() }
        if !textBuffer.isEmpty { flushText() }
        
        return result
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks) { block in
                switch block {
                case .text(_, let content):
                    Text(attributedMarkdown(for: content))
                        .font(compactFont ? .subheadline : .body)
                        .textSelection(.enabled)
                        .foregroundColor(isUser ? .white : .primary)
                        .fixedSize(horizontal: false, vertical: true)
                    
                case .code(_, let language, let code):
                    CodeBlockCardView(language: language, code: code)
                    
                case .table(_, let headers, let rows):
                    let columnWidths = computeColumnWidths(headers: headers, rows: rows)
                    ScrollView(.horizontal, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 0) {
                                ForEach(Array(headers.enumerated()), id: \.offset) { idx, header in
                                    Text(attributedMarkdown(for: header))
                                        .font(.caption)
                                        .fontWeight(.bold)
                                        .foregroundColor(.primary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 8)
                                        .frame(width: columnWidths[idx], alignment: .leading)
                                    if idx < headers.count - 1 {
                                        Divider()
                                    }
                                }
                            }
                            .background(Color.blue.opacity(0.12))
                            
                            Divider()
                            
                            ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                                HStack(spacing: 0) {
                                    ForEach(0..<headers.count, id: \.self) { colIdx in
                                        let cellValue = colIdx < row.count ? row[colIdx] : ""
                                        Text(attributedMarkdown(for: cellValue))
                                            .font(.caption)
                                            .foregroundColor(.primary)
                                            .textSelection(.enabled)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 7)
                                            .frame(width: columnWidths[colIdx], alignment: .leading)
                                        if colIdx < headers.count - 1 {
                                            Divider()
                                        }
                                    }
                                }
                                .background(rowIdx % 2 == 1 ? Color(.tertiarySystemBackground).opacity(0.6) : Color.clear)
                                
                                if rowIdx < rows.count - 1 {
                                    Divider()
                                }
                            }
                        }
                        .background(Color(.systemBackground))
                        .cornerRadius(10)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                        )
                    }
                }
            }
        }
    }
    
    private func computeColumnWidths(headers: [String], rows: [[String]]) -> [CGFloat] {
        headers.enumerated().map { colIdx, header in
            var maxChars = header.count
            for row in rows where colIdx < row.count {
                maxChars = max(maxChars, row[colIdx].count)
            }
            let estimated = CGFloat(maxChars) * 7.5 + 24
            return min(max(estimated, 105), 220)
        }
    }
    
    private func attributedMarkdown(for source: String) -> AttributedString {
        var text = source
        if !isUser {
            // Удаляем сноски вида [1], [2, 3] только вне инлайн-кода (`...`)
            text = stripCitationsOutsideInlineCode(text)
        }
        
        let processedLines = text.components(separatedBy: .newlines).map { line -> String in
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
        if let attributed = try? AttributedString(markdown: processedLines, options: options) {
            return attributed
        }
        return AttributedString(processedLines)
    }
    
    private func stripCitationsOutsideInlineCode(_ input: String) -> String {
        let segments = input.components(separatedBy: "`")
        return segments.enumerated().map { index, segment in
            // Нечётные сегменты находятся внутри `инлайн-кода` — их не трогаем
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
            if trimmed.hasSuffix("|") { trimmed.removeLast() }
            return trimmed.split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }
        
        let headers = splitRow(lines[0])
        guard !headers.isEmpty else { return nil }
        
        // Требуем обязательную строку-разделитель | --- | --- | во второй строке
        let separatorCells = splitRow(lines[1])
        let isSeparator = !separatorCells.isEmpty && separatorCells.allSatisfy { cell in
            let stripped = cell.replacingOccurrences(of: ":", with: "").replacingOccurrences(of: "-", with: "").trimmingCharacters(in: .whitespaces)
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

// MARK: - Карточка блока программного кода с кнопкой копирования
struct CodeBlockCardView: View {
    let language: String
    let code: String
    @State private var copied = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language)
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)
                Spacer()
                Button {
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
                    .foregroundColor(copied ? .green : .blue)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(.tertiarySystemBackground))
            
            Divider()
            
            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.primary)
                    .textSelection(.enabled)
                    .padding(10)
            }
        }
        .background(Color(.systemBackground))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
        )
    }
}
