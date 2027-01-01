import Foundation

struct AgentToast: Identifiable {
    let id = UUID()
    let message: String
    var undo: [UUID]?
}

@MainActor
extension AppViewModel {
    func feedback(_ message: String, undo: [UUID]? = nil) {
        let item = AgentToast(message:message,undo:undo)
        agentToast = item
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: undo == nil ? 3_000_000_000 : 6_000_000_000)
            if self?.agentToast?.id == item.id { self?.agentToast = nil }
        }
    }

    func undoReminder(_ ids: [UUID]) {
        guard !ids.isEmpty else { return }
        var state = agent
        state.reminders.removeAll { ids.contains($0.id) }
        state.notices.removeAll { notice in notice.job.map { ids.contains($0) } ?? false }
        agent = state
        let status = ids.count == 1 ? "Напоминание отменено" : "Напоминания отменены"
        feedback(agentWarning.isEmpty ? status : agentWarning)
    }

    // Called after the provider finished, never from a delta or a failed/cancelled request.
    func finishAgentReply(_ raw: String, turn: OmniTurn?) throws -> String {
        guard let turn else { return raw }
        try Task.checkCancellation()
        guard agentReady, agentEpoch == turn.epoch,
              sessions.first(where:{ $0.id == turn.chat })?.messages.last?.id == turn.user
        else { throw CancellationError() }
        var state = agent
        let result = turn.apply(raw,to:&state)
        if agentQuestion?.chat == turn.chat { agentQuestion = nil }
        if result.changed {
            agent = state
            if !agentWarning.isEmpty {
                feedback(agentWarning)
                return agentWarning
            }
        }
        var notes = [String]()
        if result.memory { notes.append("Память обновлена") }
        var output = result.text
        let scheduled = result.added + result.existing
        if !scheduled.isEmpty {
            var receipts = [String]()
            for item in scheduled {
                let when = item.next.formatted(date:.abbreviated,time:.shortened)
                let cadence = item.cadence == .once ? "" : " · " + item.cadence.rawValue
                let duplicate = result.existing.contains { $0.id == item.id }
                let status = item.paused || agent.options.paused ? "На паузе" : (agent.options.alerts ? "Напомню" : "Только в приложении")
                let receipt = (duplicate ? "Уже запланировано" : status) + " · " + when + cadence
                receipts.append(item.title + "\n" + receipt)
                if scheduled.count == 1 { notes.append(receipt) }
            }
            if scheduled.count > 1 {
                if !result.added.isEmpty { notes.append("Новых напоминаний · \(result.added.count)") }
                if !result.existing.isEmpty { notes.append("Уже было · \(result.existing.count)") }
            }
            let lines = receipts.joined(separator:"\n\n")
            let brief = output.count < 50 && !result.memory && !turn.input.contains("?")
            output = (output.isEmpty || brief) ? lines : output + "\n\n" + lines
        } else if let question = result.question {
            agentQuestion = (turn.chat,String((turn.previousRequest ?? turn.input).prefix(350)))
            output = question
        }
        if let warning = result.warning { notes.append(warning) }
        if !notes.isEmpty {
            feedback(notes.joined(separator:" · "),undo:result.added.isEmpty ? nil : result.added.map(\.id))
        }
        if output.isEmpty { return notes.isEmpty ? "Не удалось получить ответ модели." : notes.joined(separator:" · ") }
        return output
    }

    func handleAgentCommand(_ text:String, chat:UUID) -> Bool {
        let command = agent.options.command(text)
        if OmniState.explicitNote(command) {
            guard agentReady,agent.options.personal else { feedback("Проверь настройки памяти"); return true }
            let facts = OmniCapture.notes(command)
            var book = agent.book
            guard !facts.isEmpty, facts.allSatisfy({ book.save($0) }) else {
                feedback("Не сохранено. Проверь длину и содержание записи"); return true
            }
            agent.book = book
            guard agentWarning.isEmpty else { feedback(agentWarning); return true }
            inputText = ""
            agentQuestion = nil
            feedback("Память обновлена")
            return true
        }
        guard agentReady else { return false }
        if agentQuestion?.chat == chat, ["отмена","отмени","не надо"].contains(command.lowercased()) {
            agentQuestion = nil
            inputText = ""
            feedback("Напоминание не создано")
            return true
        }
        if let web = OmniState.draft(command,chat:chat), web.online == true {
            pendingReminder = web
            return true
        }
        return false
    }
}
