import SwiftUI

struct OmniAvatar: View {
    let symbol: String
    var size: CGFloat = 44
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathing = false

    var body: some View {
        ZStack {
            Circle().fill(OmniTheme.neonGradient).opacity(0.18)
            Circle().stroke(OmniTheme.neonHorizontalGradient, lineWidth: 1.2)
            Image(systemName: symbol).font(.system(size: size * 0.45, weight: .medium))
                .foregroundStyle(OmniTheme.neonGradient)
                .scaleEffect(breathing ? 1.12 : 1)
        }
        .frame(width: size, height: size)
        .onAppear {
            if size > 40 && !reduceMotion {
                withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) { breathing = true }
            }
        }
        .accessibilityHidden(true)
    }
}

struct OmniInboxBanner: View {
    @EnvironmentObject private var vm: AppViewModel
    let item: OmniNotice
    var body: some View {
        HStack(spacing: 10) {
            Button { vm.showActivity = true } label: {
                HStack(spacing: 12) {
                    OmniAvatar(symbol: vm.agent.options.avatar, size: 32)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(vm.agent.options.display).font(.caption.bold()).foregroundStyle(OmniTheme.neonCyan)
                        Text(item.title).multilineTextAlignment(.leading).font(.subheadline).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
            }
            Button { vm.readNotice(item, visit: false) } label: {
                Image(systemName: "checkmark.circle").font(.title3).foregroundStyle(.secondary).frame(width: 40,height: 40)
            }.accessibilityLabel("Прочитано")
        }
        .buttonStyle(.plain)
        .padding(.leading, 14).padding(.trailing, 4).padding(.vertical, 9)
        .oledCard(cornerRadius: 18, elevated: true)
        .padding(.horizontal, 16)
    }
}

struct OmniDashboard: View {
    @EnvironmentObject private var vm: AppViewModel
    @State private var plan: OmniReminder?
    @State private var sortByStatus = false
    private var paused: Bool { vm.agent.options.paused || (vm.agent.options.remote && vm.remoteSchedule.paused) }
    private var tasks: [OmniReminder] {
        vm.agent.reminders.filter { !$0.suggestion }.sorted { a, b in
            if sortByStatus && a.active != b.active { return a.active }
            return a.next < b.next
        }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 15) {
                    OmniAvatar(symbol: vm.agent.options.avatar, size: 58)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(vm.agent.options.display).font(.title2.bold()).lineLimit(1)
                        Text(paused ? "Есть задачи на паузе" : "Центр активности")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { Task { await vm.setAgentPaused(!paused) } } label: {
                        Image(systemName: paused ? "play.circle" : "pause.circle").font(.title)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(paused ? "Возобновить задачи" : "Приостановить задачи")
                    .disabled(vm.remoteBusy || !vm.agentReady)
                }.padding(.vertical, 6)
                if !vm.agentWarning.isEmpty { Text(vm.agentWarning).font(.footnote).foregroundStyle(.orange) }
                if vm.agent.options.remote && !vm.remoteStatus.isEmpty {
                    Text("Сервер · " + vm.remoteStatus).font(.footnote).foregroundStyle(.secondary)
                }
            }.listRowBackground(OmniTheme.elevatedCard)
            if vm.agentReady {
                if !vm.agent.notices.isEmpty { inbox }
                Section {
                    NavigationLink { OmniPersonaView() } label: { Label("Личность и инициатива", systemImage: "person.crop.circle") }
                    NavigationLink { OmniMemoryView() } label: {
                        Label("Память", systemImage: "brain.head.profile").badge(vm.agent.book.visible.count)
                    }
                    NavigationLink { OmniRoutingView() } label: { Label("Выбор модели", systemImage: "arrow.triangle.branch") }
                    NavigationLink { OmniWatchView() } label: {
                        Label("Подборки из интернета", systemImage: "globe").badge(vm.remoteSchedule.jobs.count)
                    }
                }
                reminders
            }
        }
        .scrollContentBackground(.hidden).background(Color.black)
        .navigationTitle("Мой агент").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $plan) { item in OmniReminderEditor(draft: item) }
        .onAppear { vm.checkAgent() }
    }

    private var inbox: some View {
        Section {
            ForEach(vm.agent.notices) { item in
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        if item.unread { Circle().fill(OmniTheme.neonCyan).frame(width: 7,height: 7) }
                        Text(item.created.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(item.title).font(.body)
                    HStack {
                        if let id = item.job, let job = vm.remoteSchedule.jobs.first(where: { $0.id == id }) {
                            NavigationLink { OmniReport(job: job).onAppear { vm.readNotice(item, visit: false) } } label: { Text("Открыть подборку") }
                        } else if let chat = item.chat, vm.sessions.contains(where: { $0.id == chat }) {
                            Button("Открыть чат") { vm.readNotice(item, visit: true) }
                        }
                        Spacer()
                        if item.unread { Button("Прочитано") { vm.readNotice(item, visit: false) } }
                    }.font(.subheadline).buttonStyle(.borderless)
                }.padding(.vertical,4)
            }
        } header: {
            HStack {
                Text("Сообщения")
                Spacer()
                if vm.unreadAgentCount > 0 {
                    Button("Прочитать все") {
                        var state = vm.agent
                        for i in state.notices.indices { state.notices[i].unread = false }
                        vm.agent = state
                    }
                }
            }
        }
    }

    private var reminders: some View {
        Section {
            Button { plan = OmniReminder(title: "", next: Date().addingTimeInterval(3600)) } label: {
                Label("Новое напоминание", systemImage: "plus.circle.fill")
            }.disabled(tasks.filter { !$0.done }.count >= 40)
            ForEach(tasks) { task in
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(task.title)
                        Text(task.done ? "Выполнено" : task.paused ? "На паузе" : task.next.formatted(date: .abbreviated,time: .shortened) + " · " + task.cadence.rawValue)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Menu {
                        Button("Изменить") { plan = task }
                        if !task.done {
                            Button(task.paused ? "Возобновить" : "Пауза") {
                                if let i = vm.agent.reminders.firstIndex(where: { $0.id == task.id }) {
                                    vm.agent.reminders[i].paused.toggle()
                                    vm.checkAgent()
                                }
                            }
                        }
                        Button("Удалить", role: .destructive) {
                            vm.agent.reminders.removeAll { $0.id == task.id }
                            vm.agent.notices.removeAll { $0.job == task.id }
                        }
                    } label: { Image(systemName: "ellipsis.circle").font(.title3).frame(width: 36, height: 40) }
                }
            }
        } header: {
            HStack {
                Text("На этом iPhone")
                Spacer()
                Button(sortByStatus ? "По статусу" : "По дате") { sortByStatus.toggle() }
            }
        } footer: {
            Text("Напиши в чат «Через полчаса напомни проверить кэш». Модель определит время или задаст вопрос в чате. Отменить напоминание можно над полем ввода. Уведомления включаются в разделе «Личность и инициатива».")
        }
    }
}

private struct OmniPersonaView: View {
    @EnvironmentObject private var vm: AppViewModel
    private let symbols = ["sparkles", "moon.stars.fill", "cpu", "pawprint.fill", "atom", "bolt.fill"]
    var body: some View {
        Form {
            Section {
                Toggle("Открывать «Мой агент» при запуске", isOn: $vm.agent.options.startInHub)
                Toggle("Персонализация", isOn: $vm.agent.options.personal)
                if vm.agent.options.personal {
                    HStack {
                        OmniAvatar(symbol: vm.agent.options.avatar)
                        TextField("Имя ассистента", text: $vm.agent.options.name)
                            .onChange(of: vm.agent.options.name) { _, value in
                                if value.count > 24 { vm.agent.options.name = String(value.prefix(24)) }
                            }
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 36))]) {
                        ForEach(symbols, id: \.self) { symbol in
                            Button { vm.agent.options.symbol = symbol } label: {
                                Image(systemName: symbol).frame(width: 36, height: 36)
                                    .foregroundStyle(vm.agent.options.symbol == symbol ? OmniTheme.neonCyan : Color.secondary)
                                    .background(vm.agent.options.symbol == symbol ? Color.cyan.opacity(0.13) : Color.clear, in: Circle())
                            }.buttonStyle(.borderless).accessibilityLabel(Text(symbol))
                        }
                    }
                    Picker("Стиль", selection: $vm.agent.options.tone) {
                        ForEach(OmniTone.allCases, id:\.self) { Text($0.rawValue).tag($0) }
                    }
                }
            } footer: { Text("При отключении имя, стиль, профиль и воспоминания не добавляются в новые запросы. Автозапись и передача воспоминаний облачным моделям выключаются. История и синхронизация управляются отдельно.") }
            Section {
                Toggle("Писать первым", isOn: $vm.agent.options.proactive).disabled(!vm.agent.options.personal)
                if vm.agent.options.proactive && vm.agent.options.personal {
                    Picker("Не чаще", selection: $vm.agent.options.gapHours) {
                        Text("Раз в 6 часов").tag(6)
                        Text("Раз в сутки").tag(24)
                        Text("Раз в 3 дня").tag(72)
                    }
                    Stepper("Тишина с \(vm.agent.options.quietFrom):00", value: $vm.agent.options.quietFrom, in: 0...23)
                    Stepper("До \(vm.agent.options.quietUntil):00", value: $vm.agent.options.quietUntil, in: 0...23)
                    if let queued = vm.agent.reminders.first(where: { $0.suggestion && $0.active }) {
                        Text(queued.title)
                        Text(queued.next.formatted(date: .abbreviated, time: .shortened)).font(.caption)
                        Button("Не возвращаться к этой теме") { vm.agent.reminders.removeAll { $0.id == queued.id } }
                    }
                }
            } footer: { Text("Омни может вернуться к отложенной теме, проекту или предложить проверку при повторных промахах кэша локальной модели. Тишина действует только на инициативу. Одинаковые часы отключают тишину.") }
            Section {
                Toggle("Уведомления на iPhone", isOn: Binding(get: { vm.agent.options.alerts }, set: { value in
                    if value { Task { await vm.allowAlerts(remote: false) } }
                    else { vm.agent.options.alerts = false }
                }))
                if !vm.agentWarning.isEmpty { Text(vm.agentWarning).font(.footnote).foregroundStyle(.orange) }
            } footer: { Text("Без уведомлений новые сообщения видны при открытии приложения. На экран блокировки выводится только общее описание.") }
        }
        .onChange(of: vm.agent.options.personal) { _, value in
            if !value { vm.agent.options.learn = false; vm.agent.options.cloudRecall = false; vm.agent.options.proactive = false; vm.removeInitiatives() }
        }
        .onChange(of: vm.agent.options.proactive) { _, value in if !value { vm.removeInitiatives() } }
        .onChange(of: vm.agent.options.quietFrom) { _, _ in vm.adjustQuiet() }
        .onChange(of: vm.agent.options.quietUntil) { _, _ in vm.adjustQuiet() }
        .onChange(of: vm.agent.options.gapHours) { _, _ in vm.adjustQuiet() }
        .navigationTitle("Личность и инициатива")
    }
}

private struct OmniRoutingView: View {
    @EnvironmentObject private var vm: AppViewModel
    var body: some View {
        Form {
            Section {
                Toggle("Автовыбор в облачном режиме", isOn: $vm.agent.options.automatic)
                if vm.agent.options.automatic {
                    Toggle("Сначала загруженная локальная модель", isOn: $vm.agent.options.preferLocal)
                    Stepper("До \(vm.agent.options.dailyCloudMax) запросов в сутки", value: $vm.agent.options.dailyCloudMax, in: 0...200)
                    LabeledContent("Сегодня на устройстве", value: String(vm.agent.count(at: Date())))
                    if !vm.lastRoute.isEmpty { Text(vm.lastRoute).font(.footnote).foregroundStyle(.secondary) }
                }
            } footer: {
                Text("Авто может передать диалог и вложения другому подключённому провайдеру. Выбор зависит от типа вопроса, вложений и каталога. Для облака подходят только подтверждённые бесплатные текстовые маршруты. Лимит считает попытки автоответа, включая ошибки. Поиск, медиа, ручной режим и консилиум оплачиваются отдельно по своим тарифам.")
            }
            Section {
                Text("Для работы без облачной модели выбери локальный режим в чате. Веб-поиск и синхронизация управляются отдельно.")
                if vm.selectedMode != .cloud && vm.agent.options.automatic {
                    Button("Переключиться в облачный режим") { vm.selectedMode = .cloud; vm.saveSettings() }
                }
            }
        }.navigationTitle("Выбор модели")
    }
}

struct OmniHubSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            OmniDashboard()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
                }
        }
        .preferredColorScheme(.dark)
    }
}
