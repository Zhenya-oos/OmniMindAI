import SwiftUI

struct ChatView: View {
    @EnvironmentObject var appState: AppViewModel

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                headerControls

                Divider()

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            ForEach(appState.messages) { msg in
                                MessageBubbleView(message: msg)
                                    .id(msg.id)
                            }
                        }
                        .padding()
                    }
                    .onChange(of: appState.messages.count) { _, _ in
                        if let lastId = appState.messages.last?.id {
                            withAnimation {
                                proxy.scrollTo(lastId, anchor: .bottom)
                            }
                        }
                    }
                }

                if let banner = appState.statusBanner {
                    HStack(spacing: 8) {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text(banner)
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 6)
                    .background(Color(.secondarySystemBackground))
                }

                Divider()
                inputBar
            }
            .navigationTitle("OmniMind AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        appState.clearChat()
                    } label: {
                        Image(systemName: "trash")
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    private var headerControls: some View {
        VStack(spacing: 10) {
            Picker("Режим ИИ", selection: $appState.selectedMode) {
                ForEach(AIMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if appState.selectedMode != .local {
                Toggle(isOn: $appState.useWebSearch) {
                    Label("Живой поиск в интернете (Tavily)", systemImage: "globe")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .tint(.indigo)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(Color(.systemBackground))
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            TextField("Спроси о чём угодно...", text: $appState.inputText, axis: .vertical)
                .lineLimit(1...5)
                .padding(10)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(16)

            Button {
                Task {
                    await appState.sendMessage()
                }
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 32))
                    .foregroundColor(appState.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || appState.isGenerating ? .gray : .indigo)
            }
            .disabled(appState.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || appState.isGenerating)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }
}

struct MessageBubbleView: View {
    let message: ChatMessage

    var body: some View {
        HStack(alignment: .top) {
            if message.role == .user { Spacer(minLength: 40) }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 6) {
                if let badge = message.agentBadge, message.role == .assistant {
                    Text(badge)
                        .font(.caption2.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.indigo.opacity(0.2))
                        .foregroundColor(.indigo)
                        .cornerRadius(6)
                }

                Text(LocalizedStringKey(message.content.isEmpty && message.isStreaming ? "Думаю..." : message.content))
                    .textSelection(.enabled)
                    .padding(12)
                    .background(message.role == .user ? Color.indigo : Color(.secondarySystemBackground))
                    .foregroundColor(.white)
                    .cornerRadius(16)

                if !message.sources.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Источники:")
                            .font(.caption2.bold())
                            .foregroundColor(.secondary)
                        ForEach(message.sources) { src in
                            if let url = URL(string: src.url) {
                                Link("• \(src.title)", destination: url)
                                    .font(.caption2)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(.top, 2)
                }
            }

            if message.role != .user { Spacer(minLength: 20) }
        }
    }
}
