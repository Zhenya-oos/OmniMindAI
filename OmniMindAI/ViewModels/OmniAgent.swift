import Foundation
import UIKit
import UserNotifications

@MainActor
extension AppViewModel {
    var unreadAgentCount: Int { agent.notices.filter(\.unread).count }

    func openAgentAccount() {
        let owner = agentOwner
        agentEpoch = UUID()
        agentToast = nil
        agentQuestion = nil
        previousCacheMiss = nil
        remoteBusy = false
        memoryBusy = false
        memoryStatus = ""
        remoteStatus = ""
        pushStatus = ""
        agentWarning = ""
        lastRoute = ""
        remoteSchedule = OmniSchedule()
        pendingReminder = nil
        showActivity = false
        agentReady = false
        do {
            agent = try OmniStore(owner: owner).load()
            agentReady = true
            agent.book.forgetSources(Set(deletedChats.keys).union(agent.options.excludedChats ?? []))
        } catch {
            agent = OmniState()
            agentWarning = "Не удалось открыть память. Файл сохранён без изменений. Запись отключена до перезапуска."
        }
        let epoch = agentEpoch
        OmniNotifications.onTap = { [weak self] in self?.showActivity = true }
        OmniNotifications.onToken = { [weak self] token in
            guard let self, self.agentEpoch == epoch, self.agent.options.push, self.agent.options.remote else { return }
            guard let token else {
                self.pushStatus = "Не удалось зарегистрировать push. Проверьте сеть и подпись с Push Notifications."
                return
            }
            Task {
                let deadline = ProcessInfo.processInfo.systemUptime + 45
                while (self.remoteBusy || self.cloudBusy) && self.agent.options.push && self.agentEpoch == epoch {
                    if ProcessInfo.processInfo.systemUptime > deadline {
                        self.pushStatus = "Регистрация на сервере не подтверждена"
                        return
                    }
                    do { try await Task.sleep(nanoseconds:300_000_000) } catch { return }
                }
                guard epoch == self.agentEpoch, self.agent.options.push, self.agent.options.remote else { return }
                let ok = await self.remoteCommand("device", token: token)
                if self.agentEpoch == epoch { self.pushStatus = ok ? "Устройство зарегистрировано" : "Регистрация на сервере не подтверждена" }
            }
        }
        if OmniNotifications.pendingOpen { showActivity = true; OmniNotifications.pendingOpen = false }
        checkAgent()
        scheduleAlerts()
        if agent.options.remote && agent.options.push && agentSignedIn {
            Task { @MainActor in
                guard epoch == self.agentEpoch else { return }
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    func agentChanged(_ old: OmniState) -> Bool {
        guard agentReady, agent != old else { return true }
        do {
            try OmniStore(owner: agentOwner).save(agent)
            agentWarning = ""
        } catch { agentWarning = "Изменения не сохранены. Проверьте свободное место."; return false }
        if old.options != agent.options || old.reminders != agent.reminders { scheduleAlerts() }
        return true
    }
    func scheduleAlerts() {
        let epoch = agentEpoch
        OmniNotifications.rebuild(agent) { [weak self] in
            if self?.agentEpoch == epoch { self?.agentWarning = "Не удалось запланировать уведомление в iOS." }
        }
    }
    func allowAlerts(remote: Bool) async {
        let epoch = agentEpoch
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert,.sound])) == true
        guard epoch == agentEpoch else { return }
        guard ok else { agentWarning = "Разрешите уведомления в настройках iOS."; return }
        if remote {
            guard agent.options.remote && agentCloudReady else { return }
            agent.options.push = true
            pushStatus = "Ожидаем регистрацию устройства…"
            UIApplication.shared.registerForRemoteNotifications()
        } else { agent.options.alerts = true }
    }
    func checkAgent() {
        guard agentReady else { return }
        var state = agent
        state.tick()
        if state != agent { agent = state }
    }
    func removeInitiatives() {
        previousCacheMiss = nil
        var next = agent
        next.reminders.removeAll { $0.suggestion }
        next.notices.removeAll { $0.suggestion }
        agent = next
    }
    func readNotice(_ item: OmniNotice, visit: Bool) {
        if let i = agent.notices.firstIndex(where: { $0.id == item.id }) { agent.notices[i].unread = false }
        if visit, let chat = item.chat, let session = sessions.first(where: { $0.id == chat }) {
            selectChat(session); showActivity = false; agentVisit = UUID()
        }
    }

    func runAgentLoop() async {
        let epoch = agentEpoch
        while activeLoopEpoch == epoch {
            guard epoch == agentEpoch, !Task.isCancelled else { return }
            do { try await Task.sleep(nanoseconds:100_000_000) } catch { return }
        }
        guard epoch == agentEpoch, !Task.isCancelled else { return }
        activeLoopEpoch = epoch
        defer { if activeLoopEpoch == epoch { activeLoopEpoch = nil } }
        scheduleAlerts()
        var cycle = 0
        while !Task.isCancelled && agentEpoch == epoch {
            checkAgent()
            if cycle % 6 == 0 && agentCloudReady && agentReady {
                if agent.options.remote { await remoteCommand("list") }
                guard !Task.isCancelled && epoch == agentEpoch else { return }
                if agent.options.sync { await syncNotebook() }
            }
            cycle += 1
            do { try await Task.sleep(nanoseconds: 10_000_000_000) } catch { return }
        }
    }

    func syncNotebook() async {
        guard agentReady, agentCloudReady, agent.options.sync, !memoryBusy else { return }
        let epoch = agentEpoch
        memoryBusy = true
        memoryStatus = "Синхронизация…"
        defer { if epoch == agentEpoch { memoryBusy = false } }
        do {
            let bearer = try await cloudAccount.accessToken()
            try await OmniSync.reconcile(read: {
                guard self.agentEpoch == epoch, self.agent.options.sync, self.agentCloudReady else { throw CancellationError() }
                return self.agent.book.rows
            }, apply: { rows in
                var book = OmniNotebook(rows:rows)
                book.forgetSources(Set(self.deletedChats.keys).union(self.agent.options.excludedChats ?? []))
                self.agent.book = book
            }, exchange: { rev, items in
                guard epoch == self.agentEpoch, self.agent.options.sync, self.agentCloudReady else { throw CancellationError() }
                struct Call: Encodable { let expected_rev: Int?; let items: [OmniFact]? }
                let request = try JSONEncoder().encode(Call(expected_rev: rev, items: items))
                let data = try await self.cloudAccount.request("/rest/v1/rpc/omni_sync_v5", body: request, token: bearer)
                return try JSONDecoder().decode(OmniSyncReply.self, from: data)
            })
            if epoch == agentEpoch && agent.options.sync { memoryStatus = "Сверено с Supabase · " + Date().formatted(date: .omitted, time: .shortened) }
        } catch {
            if epoch == agentEpoch && agent.options.sync && !Task.isCancelled {
                memoryStatus = "Нет подтверждения синхронизации. Проверьте сеть и миграцию 5.0."
            }
        }
    }

    @discardableResult
    func remoteCommand(_ op: String, item: OmniReminder? = nil, id: UUID? = nil, token: String? = nil) async -> Bool {
        let unregister = op == "device" && token == nil
        guard agentSignedIn, agentReady, (unregister || agentCloudReady), !remoteBusy else { return false }
        let epoch = agentEpoch
        remoteBusy = true
        defer { if epoch == agentEpoch { remoteBusy = false } }
        do {
            let bearer = try await cloudAccount.accessToken()
            guard epoch == agentEpoch, agentSignedIn, (unregister || agentCloudReady) else { return false }
            var body: [String:Any] = ["op":op]
            if let item {
                body["subject"] = item.title
                body["run_at"] = item.next.timeIntervalSince1970
                body["days"] = item.cadence.days
                body["job"] = item.id.uuidString
            }
            if let id { body["job"] = id.uuidString }
            if let token { body["token"] = token }
            let data = try await cloudAccount.request("/rest/v1/rpc/omni_jobs_v5", body: JSONSerialization.data(withJSONObject: body), token: bearer)
            guard epoch == agentEpoch, agentSignedIn, (unregister || agentCloudReady) else { return false }
            let result = try JSONDecoder().decode(OmniSchedule.self, from: data)
            var next = agent
            let scheduled = Set(result.jobs.map(\.id))
            next.notices.removeAll { $0.server == true && $0.job.map(scheduled.contains) != true }
            for job in result.jobs {
                guard let stamp = job.changed ?? job.ran else { continue }
                let updated = Date(timeIntervalSince1970: stamp)
                guard !next.notices.contains(where: { $0.job == job.id && abs($0.created.timeIntervalSince(updated)) < 0.001 }) else { continue }
                let label = job.problem == nil ? "Подборка готова" : "Не удалось обновить подборку"
                next.notices.removeAll { $0.job == job.id }
                next.notices.insert(OmniNotice(title: label + " · " + job.topic, created: updated, job: job.id, server: true), at: 0)
            }
            if op == "delete", let id { next.notices.removeAll { $0.job == id } }
            next.notices = Array(next.notices.sorted { $0.created > $1.created }.prefix(100))
            next.options.remote = true
            if op == "device" && token == nil { next.options.push = false; pushStatus = "" }
            agent = next
            remoteSchedule = result
            remoteStatus = "Обновлено · " + Date().formatted(date: .omitted, time: .shortened)
            return true
        } catch {
            if epoch == agentEpoch && !Task.isCancelled {
                remoteStatus = "Команда не подтверждена. Проверьте подключение, миграцию 5.0 и лимит задач."
            }
            return false
        }
    }

    func setAgentPaused(_ value: Bool) async {
        if value { agent.options.paused = true }
        if agent.options.remote {
            guard await remoteCommand(value ? "stop" : "start") else {
                if value { remoteStatus = "На iPhone задачи остановлены. Пауза сервера не подтверждена. Проверьте раздел подборок." }
                return
            }
        }
        agent.options.paused = value
        checkAgent()
    }

    func routeCandidate(_ id: String) -> OmniRoute {
        if isRouterModel(id) {
            let catalog = RouterPricingRegistry.shared
            return OmniRoute(id: id, vision: catalog.vision(id), free: catalog.free(id) == true, variable: catalog.requiresConsent(id))
        }
        return OmniRoute(id: id, vision: AnyModelCatalog.visionSupport(id), free: AnyModelCatalog.isConfirmedFree(id))
    }
    func checkAutoTariff(_ id: String) throws {
        let current = routeCandidate(id)
        guard agent.options.automatic, agent.count(at: Date()) < agent.options.dailyCloudMax, current.free, !current.variable, isChatModelAvailable(id) else {
            throw CloudFailure(message: "Тариф изменился. Автоматический запрос отменён.")
        }
    }
}

extension AppViewModel {
    func clearSuggestions(for id: UUID) {
        var next = agent
        next.reminders.removeAll { $0.suggestion && $0.chat == id }
        next.notices.removeAll { $0.suggestion && $0.chat == id }
        if next != agent { agent = next }
    }
}

extension AppViewModel {
    func adjustQuiet() {
        var next = agent
        for i in next.reminders.indices where next.reminders[i].suggestion {
            let item = next.reminders[i]
            let earliest = max(item.next, (next.lastInitiative ?? .distantPast).addingTimeInterval(Double(next.options.gapHours) * 3600))
            next.reminders[i].next = next.options.afterQuiet(earliest)
        }
        agent = next
    }
}
