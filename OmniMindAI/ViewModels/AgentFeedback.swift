import Foundation

struct AgentToast: Identifiable {
    let id = UUID()
    let message: String
    var undo: UUID?
}

@MainActor
extension AppViewModel {
    func feedback(_ message: String, undo: UUID? = nil) {
        let item = AgentToast(message:message,undo:undo)
        agentToast = item
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: undo == nil ? 3_000_000_000 : 6_000_000_000)
            if self?.agentToast?.id == item.id { self?.agentToast = nil }
        }
    }

    func undoReminder(_ id: UUID) {
        agent.reminders.removeAll { $0.id == id }
        agent.notices.removeAll { $0.job == id }
        feedback(agentWarning.isEmpty ? "Напоминание отменено" : agentWarning)
    }

    func rememberTurn(_ text:String, chat:UUID, previous:String? = nil) {
        guard agentReady else { return }
        let old = agent.book
        agent.observe(text,chat:chat,previous:previous)
        if old != agent.book {
            feedback(agentWarning.isEmpty ? "Память обновлена" : agentWarning)
            return
        }
        let command = agent.options.command(text)
        guard agent.options.personal,agent.options.learn,OmniCapture.allowed(command),
              !command.contains("?"),command.count <= 900,
              command.range(of:#"(?i)\b(?:я|меня|моя|мой|мне|моё|мои|my|i)\b"#,options:.regularExpression) != nil,
              OmniCapture.fragments(command,explicit:false).isEmpty,
              !LocalLLMService.shared.isModelLoaded, semanticWork == nil else { return }
        let epoch = agentEpoch
        semanticWork = Task { [weak self] in
            let facts = await OmniCapture.semantic(command)
            guard let self, self.agentEpoch == epoch else { return }
            defer { self.semanticWork = nil }
            guard !Task.isCancelled,self.agentReady,self.agent.options.personal,self.agent.options.learn,
                  self.sessions.contains(where: { $0.id == chat }),self.agent.book == old else { return }
            var book = old
            for item in facts where !book.visible.contains(where: { $0.text == item.text }) { book.save(item) }
            if book != old {
                self.agent.book = book
                self.feedback(self.agentWarning.isEmpty ? "Память обновлена" : self.agentWarning)
            }
        }
    }

    func handleAgentCommand(_ text:String, chat:UUID) -> Bool {
        let command = agent.options.command(text)
        if OmniState.explicitNote(command) {
            guard agentReady,agent.options.personal else { feedback("Проверь настройки памяти"); return true }
            let facts = OmniCapture.fragments(command,explicit:true)
            var book = agent.book
            guard !facts.isEmpty, facts.allSatisfy({ book.save($0) }) else {
                feedback("Не сохранено. Проверь текст и лимит памяти"); return true
            }
            agent.book = book
            guard agentWarning.isEmpty else { feedback(agentWarning); return true }
            inputText = ""
            agentQuestion = nil
            feedback("Память обновлена")
            return true
        }
        guard agentReady else { return false }
        let start = command.range(of:#"(?i)^(?:омни[, ]+\s*)?(?:напомни(?: мне)?|remind me)\b"#,options:.regularExpression)
        var line = command
        if let waiting = agentQuestion, waiting.chat == chat, start == nil {
            if ["отмена","отмени","не надо"].contains(command.lowercased()) {
                agentQuestion = nil; inputText = ""; return true
            }
            if command.range(of:#"(?i)^(?:в |к |на |через |завтра|сегодня|послезавтра|кажд|ежедневно|\d)"#,options:.regularExpression) != nil {
                let answer = command.range(of:#"^\d{1,2}$"#,options:.regularExpression) == nil ? command : "в " + command
                line = waiting.line + " " + answer
            } else { agentQuestion = nil }
        }
        if start != nil || line != command {
            guard let item = OmniTime.parse(line,chat:chat) else {
                if let start, command[start.upperBound...].range(of:#"(?i)^\s*,?\s*(?:кто|как|где|почему|что такое|когда)\b"#,options:.regularExpression) != nil { return false }
                let missing = line.range(of:#"(?i)\b(?:через|в\s+\d+|\d+:\d+|к\s+\d+)\b"#,options:.regularExpression) == nil
                if missing && line.count < 310 {
                    agentQuestion = (chat,line)
                    inputText = ""
                } else {
                    agentQuestion = nil
                    inputText = line
                    feedback("Уточни текст и время в сообщении")
                }
                return true
            }
            guard agent.reminders.filter({ !$0.suggestion && !$0.done }).count < 40 else {
                feedback("Уже запланировано 40 напоминаний"); return true
            }
            agent.reminders.append(item)
            guard agentWarning.isEmpty else {
                let error = agentWarning
                agent.reminders.removeAll { $0.id == item.id }
                feedback(error); return true
            }
            inputText = ""
            agentQuestion = nil
            let status = agent.options.paused ? "На паузе" : (agent.options.alerts ? "Напомню" : "Только в приложении")
            let repeatText = item.cadence == .once ? "" : " · " + item.cadence.rawValue
            feedback(status + " · " + item.next.formatted(date:.abbreviated,time:.shortened) + repeatText,undo:item.id)
            return true
        }
        if let web = OmniState.draft(command,chat:chat), web.online == true {
            pendingReminder = web
            return true
        }
        return false
    }
}
