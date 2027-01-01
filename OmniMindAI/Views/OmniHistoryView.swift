import SwiftUI

struct OmniHistorySettings: View {
    @EnvironmentObject private var vm: AppViewModel
    var body: some View {
        Section {
            Toggle("Учитывать прошлые чаты", isOn:Binding(
                get:{ vm.agent.options.usesHistory },
                set:{ vm.agent.options.history = $0; vm.historyIndex = OmniHistory() }
            )).disabled(!vm.agent.options.personal)
            if vm.agent.options.usesHistory {
                Toggle("Передавать выдержки в облако", isOn:Binding(
                    get:{ vm.agent.options.permitsHistory(cloud:true) },
                    set:{ vm.agent.options.cloudHistory = $0 }
                )).disabled(!vm.agent.options.cloudRecall)
            }
            NavigationLink {
                OmniHistoryView()
            } label: { Label("Диалоги и исключения",systemImage:"clock.arrow.circlepath") }
            NavigationLink {
                OmniProfileView()
            } label: { Label("Что обо мне знает Омни",systemImage:"person.text.rectangle") }
        } header: {
            Text("Связь между чатами")
        } footer: {
            Text("Омни ищет на устройстве. В облачный запрос могут попасть отрывки других диалогов, в том числе личные данные. Для этого включи обе настройки передачи в облако. Очистка записей не удаляет исходные чаты.")
        }
    }
}

private struct OmniProfileView: View {
    @EnvironmentObject private var vm: AppViewModel
    var body: some View {
        List {
            if !vm.userProfile.isEmpty {
                Section("Ручной профиль") { Text(vm.userProfile) }
            }
            let projects = Dictionary(grouping:vm.agent.book.visible.filter { $0.topic != nil }) {
                OmniCapture.normalized($0.topic ?? "")
            }
            ForEach(projects.keys.sorted(),id:\.self) { key in
                if let rows = projects[key], let title = rows.first?.topic {
                    Section(title) {
                        ForEach(rows) { fact in
                            VStack(alignment:.leading,spacing:4) {
                                Text(fact.kind.rawValue + " · " + fact.changed.formatted(date:.numeric,time:.omitted))
                                    .font(.caption).foregroundStyle(.secondary)
                                Text(fact.text)
                                if let id = fact.sourceChats?.last, vm.sessions.contains(where:{ $0.id == id }) {
                                    NavigationLink("Открыть источник") { OmniSourceView(id:id) }.font(.caption)
                                }
                            }
                        }
                    }
                }
            }
            ForEach(MemoryKind.allCases,id:\.self) { kind in
                let facts = vm.agent.book.visible.filter { $0.kind == kind && $0.topic == nil }
                if !facts.isEmpty {
                    Section(kind.rawValue) {
                        ForEach(facts) { fact in
                            VStack(alignment:.leading,spacing:6) {
                                Text(fact.text)
                                Text(fact.changed,style:.date).font(.caption).foregroundStyle(.secondary)
                                ForEach(fact.sourceChats ?? [],id:\.self) { id in
                                    if let source = vm.sessions.first(where:{ $0.id == id }) {
                                        NavigationLink(source.title) { OmniSourceView(id:id) }.font(.caption)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if vm.userProfile.isEmpty && vm.agent.book.visible.isEmpty {
                Text("Пока нет записей. Сведения из чатов можно посмотреть в разделе «Диалоги и исключения».")
            }
        }.navigationTitle("Сведения обо мне").navigationBarTitleDisplayMode(.inline)
    }
}

private struct OmniHistoryView: View {
    @EnvironmentObject private var vm: AppViewModel
    @State private var query = ""
    @State private var results = [OmniPassage]()
    @State private var busy = true
    @State private var excluding: UUID?
    private var excluded: [ChatSession] { vm.persistentSessions.filter { vm.isExcluded($0.id) } }
    private var key: String {
        vm.agentEpoch.uuidString + query + (vm.agent.options.excludedChats ?? []).map(\.uuidString).joined()
            + vm.sessions.map { $0.id.uuidString + String($0.updatedAt.timeIntervalSince1970) }.joined()
    }
    var body: some View {
        List {
            if !excluded.isEmpty {
                Section("Исключены на этом устройстве") {
                    ForEach(excluded) { chat in
                        Button { vm.includeChat(chat.id,include:true) } label: {
                            Label("Вернуть · " + chat.title,systemImage:"plus.circle")
                        }
                    }
                }
            }
            Section {
                if busy { ProgressView("Собираю выдержки…") }
                else if results.isEmpty { Text("Подходящих фрагментов нет.") }
                ForEach(results) { hit in
                    NavigationLink { OmniSourceView(id:hit.id) } label: {
                        VStack(alignment:.leading,spacing:6) {
                            Text(hit.title).font(.headline).lineLimit(2)
                            Text(hit.synopsis).font(.subheadline).foregroundStyle(.secondary).lineLimit(8)
                        }
                    }.swipeActions(allowsFullSwipe:false) {
                        Button("Исключить",role:.destructive) { excluding = hit.id }
                    }
                }
            } header: { Text("Выдержки из диалогов") }
            footer: { Text("Смахни диалог влево, чтобы исключить его. Для нового разговора без истории открой «Временный чат» в списке чатов.") }
            if query.isEmpty && !busy {
                let found = Set(results.map(\.id))
                ForEach(vm.historyCandidates.filter { !found.contains($0.id) }) { chat in
                    Button("Исключить · " + chat.title) { excluding = chat.id }
                }
            }
        }
        .navigationTitle("Диалоги и исключения").navigationBarTitleDisplayMode(.inline)
        .searchable(text:$query,prompt:"Тема, проект или решение")
        .task(id:key) {
            busy = true
            results = []
            do { try await Task.sleep(nanoseconds:220_000_000) } catch { return }
            let epoch = vm.agentEpoch
            let rows = await vm.historyIndex.search(vm.historyCandidates,epoch:epoch,query:query,browse:true)
            guard !Task.isCancelled, epoch == vm.agentEpoch else { return }
            results = rows
            busy = false
        }
        .confirmationDialog("Исключить чат и удалить связанные автозаписи? Сам диалог сохранится.",isPresented:Binding(
            get:{ excluding != nil },set:{ if !$0 { excluding = nil } }),titleVisibility:.visible,presenting:excluding) { id in
                Button("Исключить",role:.destructive) {
                    vm.includeChat(id,include:false)
                    excluding = nil
                }
            }
    }
}

struct OmniSourceView: View {
    @EnvironmentObject private var vm: AppViewModel
    let id: UUID
    var body: some View {
        Group {
            if let chat = vm.sessions.first(where:{ $0.id == id }), !vm.isExcluded(id) {
                List(chat.messages) { message in
                    VStack(alignment:.leading,spacing:6) {
                        HStack {
                            Text(message.role == .user ? "Ты" : "Омни")
                            Spacer()
                            Text(message.timestamp,style:.date)
                        }.font(.caption).foregroundStyle(.secondary)
                        Text(message.content).textSelection(.enabled)
                    }
                }.navigationTitle(chat.title)
            } else { Text("Источник больше недоступен") }
        }.navigationBarTitleDisplayMode(.inline)
    }
}

struct OmniSourceButton: View {
    @EnvironmentObject private var vm: AppViewModel
    @State private var showing = false
    let message: ChatMessage
    var body: some View {
        let sources = vm.sourcesFor(message)
        if !sources.isEmpty {
            Button { showing = true } label: {
                Label("Из истории · \(sources.count)",systemImage:"clock.arrow.circlepath")
                    .font(.caption).foregroundStyle(OmniTheme.neonCyan)
            }.sheet(isPresented:$showing) {
                NavigationStack {
                    List(sources) { chat in
                        NavigationLink(chat.title) { OmniSourceView(id:chat.id) }
                    }.navigationTitle("Источники из истории").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Закрыть") { showing = false } } }
                }
            }
        }
    }
}
