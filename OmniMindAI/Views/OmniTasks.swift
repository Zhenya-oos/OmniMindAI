import SwiftUI

struct OmniReminderEditor: View {
    @EnvironmentObject private var vm: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @State var draft: OmniReminder
    var fromChat = false
    var remote = false
    @State private var working = false
    @State private var message = ""
    init(draft: OmniReminder, fromChat: Bool = false, remote: Bool = false) {
        _draft = State(initialValue: draft)
        self.fromChat = fromChat
        self.remote = remote
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(remote ? "Тема поиска" : "О чём напомнить?", text: $draft.title, axis: .vertical).lineLimit(2...6)
                    DatePicker("Начало", selection: $draft.next, in: Date()..., displayedComponents: [.date,.hourAndMinute])
                    Picker("Повтор", selection: $draft.cadence) {
                        ForEach(OmniCadence.allCases, id:\.self) { Text($0.rawValue).tag($0) }
                    }
                } footer: {
                    if remote {
                        Text("Сохранение включит проверку сервера. На сервер уйдут тема и расписание. Тема передаётся Tavily. При повторе интервал составляет 24 часа или 7 суток. Для выполнения нужен запущенный обработчик.")
                    } else {
                        Text("Проверь время перед сохранением. Напоминание остаётся на устройстве.")
                    }
                }
                if remote && !vm.agentCloudReady {
                    Text("Для подборок войди в аккаунт OmniMind. Нужен подключённый сервер.").foregroundStyle(.orange)
                }
                if !remote && !vm.agent.options.alerts {
                    Button("Разрешить уведомления") { Task { await vm.allowAlerts(remote: false) } }
                    Text("Без разрешения напоминание появится только в приложении.").font(.footnote)
                }
                if (remote && vm.remoteSchedule.paused) || (!remote && vm.agent.options.paused) { Text("Задачи приостановлены. Возобнови их в центре активности.").foregroundStyle(.orange) }
                if !message.isEmpty { Text(message).foregroundStyle(.orange) }
                if !vm.agentWarning.isEmpty { Text(vm.agentWarning).foregroundStyle(.orange) }
            }
            .navigationTitle(remote ? "Новая подборка" : "Напоминание").navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(working)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Отмена") { dismiss() }.disabled(working) }
                ToolbarItem(placement:.confirmationAction) {
                    Button(remote ? "Запланировать" : "Сохранить") { Task { await save() } }
                        .disabled(working || (remote && (vm.remoteBusy || !vm.agentCloudReady)))
                }
            }
        }
    }
    private func save() async {
        var item = draft
        item.title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard vm.agentReady, (2...300).contains(item.title.count), item.next > Date() else {
            message = "Укажи от 2 до 300 знаков и будущее время."; return
        }
        item.done = false
        item.paused = false
        if remote {
            guard OmniCapture.safe(item.title) else { message = "Укажи только тему без ссылок и личных данных."; return }
            working = true
            defer { working = false }
            guard await vm.remoteCommand("create", item: item) else { message = vm.remoteStatus; return }
        } else {
            var next = vm.agent
            next.reminders.removeAll { $0.id == item.id }
            guard next.reminders.filter({ !$0.suggestion && !$0.done }).count < 40 else {
                message = "Уже запланировано 40 напоминаний."; return
            }
            next.reminders.append(item)
            vm.agent = next
            guard vm.agentWarning.isEmpty else { return }
        }
        if fromChat && item.chat == vm.currentSessionID {
            vm.inputText = ""
            vm.pendingReminder = nil
            vm.chatAlertMessage = "Запланировано на " + item.next.formatted(date: .abbreviated, time: .shortened)
        }
        dismiss()
    }
}

struct OmniWatchView: View {
    @EnvironmentObject private var vm: AppViewModel
    @State private var create = false
    @State private var remove: OmniJob?
    var body: some View {
        List {
            Section {
                if !vm.agentCloudReady { Text("Войди в аккаунт OmniMind для подключения сервера.") }
                Button(vm.agent.options.remote ? "Обновить список" : "Подключить расписание") {
                    Task { await vm.remoteCommand("list") }
                }
                if vm.remoteBusy { ProgressView() }
                if !vm.remoteStatus.isEmpty { Text(vm.remoteStatus).font(.footnote) }
                if vm.agent.options.remote {
                    Button { create = true } label: { Label("Новая подборка",systemImage:"plus.circle") }
                    Button(vm.remoteSchedule.paused ? "Возобновить серверные задачи" : "Приостановить серверные задачи") {
                        Task { await vm.remoteCommand(vm.remoteSchedule.paused ? "start" : "stop") }
                    }
                }
            } footer: { Text("В чате можно написать «Следи за новостями о DESI каждый день в 9:00». Для подборок нужны миграция 5.0, доступ на сервере и Tavily. Подключение подтверждает доступ к базе. Получение новых материалов зависит от запущенного обработчика и дневного лимита.") }
            .disabled(!vm.agentCloudReady || vm.remoteBusy)
            if vm.agent.options.remote {
                Section {
                    Toggle("Push о новых результатах", isOn: Binding(get: { vm.agent.options.push }, set: { value in
                        Task {
                            if value { await vm.allowAlerts(remote: true) }
                            else { await vm.remoteCommand("device") }
                        }
                    })).disabled(!vm.agentCloudReady || vm.remoteBusy)
                    if !vm.pushStatus.isEmpty { Text(vm.pushStatus).font(.footnote) }
                } footer: { Text("На одно устройство аккаунта. Нужна поддержка Push Notifications в подписи и настройках сервера. Без неё отчёты доступны в приложении.") }
                Section("Задачи") {
                    ForEach(vm.remoteSchedule.jobs) { job in
                        NavigationLink { OmniReport(job: job) } label: {
                            VStack(alignment:.leading,spacing:4) {
                                Text(job.topic)
                                Text(job.label + " · " + Date(timeIntervalSince1970: job.due).formatted(date: .abbreviated,time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button("Удалить",role:.destructive) { remove = job }
                            if job.state != "done" {
                                let stop = job.state == "waiting" || job.state == "running"
                                Button(stop ? "Пауза" : "Запустить") {
                                    Task { await vm.remoteCommand(stop ? "pause" : "resume",id: job.id) }
                                }.tint(.indigo)
                            }
                        }
                    }
                }.disabled(vm.remoteBusy)
                if vm.remoteSchedule.jobs.isEmpty && !vm.agent.options.push {
                    Button("Отключить проверку сервера") {
                        vm.agent.options.remote = false; vm.remoteStatus = ""
                    }.disabled(vm.remoteBusy)
                }
            }
        }
        .navigationTitle("Подборки из интернета")
        .sheet(isPresented: $create) { OmniReminderEditor(draft: OmniReminder(title:"", next:Date().addingTimeInterval(3600)), remote:true) }
        .confirmationDialog("Удалить задачу и её последний отчёт?", isPresented: Binding(get: { remove != nil },set: { if !$0 { remove = nil } }), titleVisibility:.visible, presenting:remove) { job in
            Button("Удалить",role:.destructive) { Task { await vm.remoteCommand("delete", id: job.id) } }
        }
    }
}

struct OmniReport: View {
    @EnvironmentObject private var vm: AppViewModel
    let job: OmniJob
    private var current: OmniJob { vm.remoteSchedule.jobs.first(where: { $0.id == job.id }) ?? job }
    var body: some View {
        List {
            Section {
                Text(current.topic).font(.headline)
                LabeledContent("Состояние", value: current.label)
                if let ran = current.ran { LabeledContent("Последняя попытка", value: Date(timeIntervalSince1970: ran).formatted()) }
                if let problem = current.problem { Text(problem).foregroundStyle(.orange) }
                if current.state != "done" {
                    let stop = current.state == "waiting" || current.state == "running"
                    Button(stop ? "Пауза" : "Возобновить") {
                        Task { await vm.remoteCommand(stop ? "pause" : "resume", id: current.id) }
                    }.disabled(vm.remoteBusy)
                }
            }
            if let report = current.report {
                Section("Последняя подборка за неделю") {
                    ForEach(Array(report.components(separatedBy: "\n\n").enumerated()),id:\.offset) { _, row in
                        let parts = row.components(separatedBy: "\n")
                        VStack(alignment:.leading,spacing:8) {
                            Text(parts.first ?? "").bold()
                            if parts.count > 2 { Text(parts[1]).font(.subheadline) }
                            if let url = URL(string: parts.last ?? ""), url.scheme == "https", let host = url.host {
                                Link(host, destination: url)
                            }
                        }.textSelection(.enabled).padding(.vertical,6)
                    }
                    ShareLink(item: report)
                }
            }
        }.navigationTitle("Подборка")
    }
}
