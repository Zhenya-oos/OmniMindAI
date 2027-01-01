import SwiftUI

struct OmniMemoryView: View {
    @EnvironmentObject private var vm: AppViewModel
    @State private var edit: OmniFact?
    @State private var clear = false
    @State private var search = ""
    @State private var hits: [OmniFact] = []

    var body: some View {
        List {
            Section {
                Toggle("Запоминать автоматически", isOn: $vm.agent.options.learn)
                    .disabled(!vm.agent.options.personal)
                Toggle("Передавать моделям в облаке", isOn: $vm.agent.options.cloudRecall)
                    .disabled(!vm.agent.options.personal)
                Button { edit = OmniFact(text: "", kind: .fact) } label: { Label("Добавить запись", systemImage: "plus.circle") }
                if !vm.agentWarning.isEmpty { Text(vm.agentWarning).foregroundStyle(.orange) }
            } footer: {
                Text("При автозаписи модель, которая отвечает в чате, выделяет важные факты и предлагает уточнения к прошлым записям. Проверяй их здесь. Команда «Запомни, что…» сохраняет запись без обращения к модели. Для передачи сохранённых сведений облачным моделям нужно отдельное разрешение. История чатов и ручной профиль синхронизируются отдельно.")
            }
            OmniHistorySettings()
            Section {
                Toggle("Синхронизация через Supabase", isOn: $vm.agent.options.sync)
                    .disabled(!vm.agentCloudReady && !vm.agent.options.sync)
                if vm.agent.options.sync {
                    Button("Сверить сейчас") { Task { await vm.syncNotebook() } }.disabled(vm.memoryBusy || !vm.agentCloudReady)
                    if !vm.memoryStatus.isEmpty { Text(vm.memoryStatus).font(.footnote).foregroundStyle(.secondary) }
                }
            } footer: {
                Text("Требуются вход и миграция 5.0. Синхронизируются все записи этого аккаунта. Отключение оставляет серверную копию. Для удаления сначала очисти записи и дождись успешной синхронизации.")
            }
            Section {
                if vm.agent.book.visible.isEmpty {
                    Text("Здесь появятся сведения, которые Омни сможет учитывать в других чатах.").foregroundStyle(.secondary)
                } else {
                    ForEach(search.isEmpty ? vm.agent.book.visible : hits) { item in
                        Button { edit = item } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    if item.pinned { Image(systemName: "pin.fill") }
                                    Text(item.kind.rawValue).fontWeight(.semibold)
                                    Spacer()
                                    if item.automatic { Text("Авто") }
                                    Text(item.changed, style: .date)
                                }.font(.caption).foregroundStyle(OmniTheme.neonCyan)
                                if let topic = item.topic { Text(topic).font(.caption.bold()).foregroundStyle(.secondary) }
                                Text(item.text).foregroundStyle(.primary)
                            }.padding(.vertical, 4)
                        }
                        .swipeActions {
                            Button("Удалить", role: .destructive) { vm.agent.book.remove(item.id) }
                        }
                    }
                }
            } header: { Text("Записи · \(vm.agent.book.visible.count)") }
            if !vm.agent.book.visible.isEmpty {
                Button("Очистить записи", role: .destructive) { clear = true }
            }
        }
        .navigationTitle("Память")
        .searchable(text: $search, prompt: "Поиск по смыслу и словам")
        .task(id: search) { await updateSearch() }
        .onChange(of: vm.agent.book) { _, _ in
            hits = []
            Task { await updateSearch() }
        }
        .onChange(of: vm.agent.options.sync) { _, value in
            if value { Task { await vm.syncNotebook() } } else { vm.memoryStatus = "" }
        }
        .sheet(item: $edit) { OmniFactEditor(fact: $0) }
        .confirmationDialog("Удалить все записи памяти? Чаты и ручной профиль сохранятся.", isPresented: $clear, titleVisibility: .visible) {
            Button("Удалить записи", role: .destructive) {
                var book = vm.agent.book
                for item in book.visible { book.remove(item.id) }
                vm.agent.book = book
                if vm.agent.options.sync { Task { await vm.syncNotebook() } }
            }
        }
    }

    private func updateSearch() async {
        let q = search, book = vm.agent.book
        guard !q.isEmpty else { return }
        do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
        let matches = await Task.detached {
            OmniRecall.search(book.visible, query: q, browsing: true)
        }.value
        if !Task.isCancelled && search == q && book == vm.agent.book { hits = matches }
    }
}

private struct OmniFactEditor: View {
    @EnvironmentObject private var vm: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @State var fact: OmniFact
    @State private var error = false
    init(fact: OmniFact) { _fact = State(initialValue: fact) }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Что нужно помнить?", text: $fact.text, axis: .vertical).lineLimit(3...9)
                    Picker("Категория", selection: $fact.kind) {
                        ForEach(MemoryKind.allCases, id:\.self) { Text($0.rawValue).tag($0) }
                    }
                    TextField("Проект или тема",text:Binding(get:{ fact.topic ?? "" },set:{ fact.topic = $0.isEmpty ? nil : $0 }))
                    Toggle("Закрепить", isOn: $fact.pinned)
                } footer: { Text("До 360 знаков. Закреплённые факты получают приоритет. Через 30 дней незакреплённые планы перестают автоматически попадать в запросы.") }
                if error { Text("Не удалось сохранить. Проверь текст и длину.").foregroundStyle(.orange) }
                if vm.agent.book.visible.contains(where: { $0.id == fact.id }) {
                    Button("Удалить", role:.destructive) { vm.agent.book.remove(fact.id); dismiss() }
                }
            }
            .navigationTitle("Запись памяти").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("Сохранить") {
                        var edited = fact
                        edited.automatic = false
                        edited.sourceChats = nil
                        edited.slot = OmniCapture.detect(fact.text, auto: true)?.slot
                        if vm.agent.book.save(edited) && vm.agentWarning.isEmpty { dismiss() }
                        else { error = true }
                    }
                }
            }
        }
    }
}
