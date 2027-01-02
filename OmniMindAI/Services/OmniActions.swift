import Foundation

struct OmniEffects {
    var memory = false
    var added: [OmniReminder] = []
    var existing: [OmniReminder] = []
    var question: String?
    var warning: String?
    var text = ""
    var changed: Bool { memory || !added.isEmpty }
}

extension OmniTurn {
    // All write paths require evidence from this user turn. Never accept model-provided IDs.
    private func evidence(_ quote: String, reminder: Bool = false) -> Bool {
        let q = quote.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty, q.count <= 720,
              !q.contains("[[OMNI]]"), q.contains(where: { $0.isLetter || $0.isNumber }) else { return false }
        let refusal = reminder
            ? #"(?i)не (?:надо )?(?:напомина|ставь напомин)|(?:do not|don't) remind|\bнапомни(?: мне)?[, ]+\s*(?:кто|как|где|почему|что такое|когда)\b"#
            : #"(?i)не (?:надо )?(?:запомина|сохраня)|(?<!не )\bзабудь\b|(?:do not|don't) (?:remember|save)"#
        guard input.range(of:refusal,options:.regularExpression) == nil,
              input.range(of:#"(?i)\b(?:шучу|шутка|допустим|представь|если бы|цитата|pretend|hypothetically)\b"#,options:.regularExpression) == nil else { return false }
        // Preserve word order and boundaries. Punctuation, spacing, case and ё/е
        // can differ across model tokenizers. Never use a quoted statement alone.
        let words = OmniCapture.normalized(q)
        guard !words.isEmpty else { return false }
        let source = input.replacingOccurrences(of:#"(?s)\x60{3}.*?\x60{3}|\x60[^\x60]*\x60"#,with:" OMITTEDCODEBLOCK ",options:.regularExpression)
        let quoted = #"«[^»]*»|“[^”]*”|"[^"]*""#
        let masked = source.replacingOccurrences(of:quoted,with:" OMITTEDQUOTE ",options:.regularExpression)
        func containsWords(_ text:String, _ phrase:String) -> Bool {
            (" " + OmniCapture.normalized(text) + " ").contains(" " + phrase + " ")
        }
        if containsWords(masked, words) { return true }
        guard containsWords(source,words), let regex = try? NSRegularExpression(pattern:quoted) else { return false }
        for match in regex.matches(in:source,range:NSRange(source.startIndex...,in:source)) {
            guard let r = Range(match.range,in:source) else { continue }
            let title = OmniCapture.normalized(String(source[r]))
            guard !title.isEmpty, title.split(separator:" ").count <= 8,
                  let quotedPart = (" " + words + " ").range(of:" " + title + " ") else { continue }
            let padded = " " + words + " "
            let lead = padded[..<quotedPart.lowerBound].trimmingCharacters(in:.whitespaces)
            guard lead.filter(\.isLetter).count >= 5 else { continue }
            if (" " + OmniCapture.normalized(String(source[..<r.lowerBound]))).hasSuffix(" " + lead) { return true }
        }
        return false
    }

    private func reference(_ name: String?, book: OmniNotebook) -> OmniFact? {
        guard let index = references.indices.first(where:{ "m\($0 + 1)" == name }) else { return nil }
        let item = references[index]
        guard item.automatic, !item.pinned, book.visible.contains(item) else { return nil }
        return item
    }
    private func write(_ a: OmniAction, book: inout OmniNotebook, now: Date) -> Bool {
        let kinds: [String:MemoryKind] = ["person":.person,"interest":.interest,"plan":.plan,
                                          "project":.project,"preference":.preference,"fact":.fact]
        let t = (a.text ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        let weight = min(1,max(0,a.importance ?? 0.6))
        guard (0...1).contains(weight), OmniCapture.safe(t), !t.contains("\n"), !t.contains("\r"),
              !t.contains("?"), !t.contains("[[OMNI]]"), !a.quote.contains("?"),
              a.quote.components(separatedBy:.newlines).allSatisfy({ $0.isEmpty || OmniCapture.safe($0) }),
              !t.isEmpty else { return false }
        let kind = kinds[(a.kind ?? "").lowercased()] ?? .fact
        func blank(_ value:String?) -> Bool {
            (value ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
        }
        var copy = book
        var item = OmniFact(text:t,kind:kind,automatic:true,importance:weight)
        switch a.op {
        case "create":
            guard blank(a.ref), blank(a.duplicate) else { return false }
        case "update","merge":
            guard let target = reference(a.ref,book:copy) else { return false }
            item = target
            item.text = t
            item.importance = a.importance == nil ? target.importance : weight
            if let label = a.kind, let known = kinds[label.lowercased()] { item.kind = known }
            if a.op == "merge" {
                guard let other = reference(a.duplicate,book:copy), other.id != target.id,
                      other.kind == target.kind else { return false }
                item.sourceChats = (item.sourceChats ?? []) + (other.sourceChats ?? [])
                copy.remove(other.id,now:now)
            } else if !blank(a.duplicate) { return false }
        default: return false
        }
        let key = OmniCapture.normalized(t)
        guard !key.isEmpty else { return false }
        if copy.visible.contains(where:{ $0.id != item.id && OmniCapture.normalized($0.text) == key }) {
            return a.op == "create"
        }
        if let topic = a.topic?.trimmingCharacters(in:.whitespacesAndNewlines),
           !topic.isEmpty, topic.count <= 72, OmniCapture.safe(topic), !topic.contains(where:\.isNewline) {
            item.topic = topic
        }
        item.sourceChats = Set((item.sourceChats ?? []) + [chat]).sorted { $0.uuidString < $1.uuidString }
        guard copy.save(item,now:now) else { return false }
        book = copy
        return true
    }

    func apply(_ raw: String, to state: inout OmniState, now: Date = Date()) -> OmniEffects {
        let (reply,proposal,broken) = OmniWire.unpack(raw)
        var effects = OmniEffects()
        effects.text = reply
        let original = state.book
        var book = original
        var rejection: String?
        let mayLearn = learn && state.options.learn && state.options.personal && state.options.excludedChats?.contains(chat) != true
        let mayEdit = !cloud || state.options.cloudRecall
        let actions = proposal?.actions ?? []
        let immediateSearch = input.range(of:#"(?i)\b(?:поищи|найди|погугли|иди в сеть|поиск|попробуй ещ[её] раз|search|look up)\b"#,options:.regularExpression) != nil
            && input.range(of:#"(?i)\b(?:напомн\w*|запланируй|таймер|будильник|позже|через \d+|кажд\w+|по утрам|remind\w*|schedule|every)\b"#,options:.regularExpression) == nil
        let reminders = immediateSearch ? [] : actions.filter { $0.op == "remind" || $0.op == "clarify" }
        for a in actions where ["create","update","merge"].contains(a.op) && mayLearn {
            guard evidence(a.quote) else {
                rejection = "Память · не подтверждена цитата из сообщения"
                continue
            }
            guard mayEdit || a.op == "create" else {
                rejection = "Память · доступ к прежней записи отключён"
                continue
            }
            guard write(a,book:&book,now:now) else {
                if a.op != "create" { rejection = "Память · не удалось обновить выбранную запись" }
                else if !(a.ref ?? "").isEmpty || !(a.duplicate ?? "").isEmpty { rejection = "Память · лишняя ссылка в новой записи" }
                else { rejection = "Память · не прошёл проверку текст факта или цитаты" }
                continue
            }
        }
        effects.warning = rejection
        if book != original {
            state.book = book
            effects.memory = true
        }
        if broken { effects.warning = "Не удалось разобрать действие модели" }
        let command = state.options.command(input)
        let direct = command.range(of:#"(?i)^(?:омни[, ]+\s*)?(?:напомни(?: мне)?|remind me)\b(?!\s*,?\s*(?:кто|как|где|почему|что такое|когда)\b)"#,options:.regularExpression) != nil
        var proposed: [OmniReminder] = []
        var suggested: OmniReminder?
        for action in reminders {
            let title = (action.text ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
            let cadence: [String:OmniCadence] = ["once":.once,"daily":.daily,"weekly":.weekly]
            if !evidence(action.quote,reminder:true) {
                effects.warning = "Напоминание не создано"
                effects.text = ""
            } else if action.op == "clarify" {
                effects.question = reply.contains("?") ? reply : "О чём и когда напомнить?"
            } else if (2...300).contains(title.count), !title.contains("[[OMNI]]"),
                      title.rangeOfCharacter(from:.controlCharacters) == nil,
                      let date = due(action,now:now), let repeatMode = cadence[action.cadence ?? "once"] {
                proposed.append(OmniReminder(title:title,next:date,cadence:repeatMode,chat:chat))
            } else {
                effects.question = "Уточни, пожалуйста, о чём и когда напомнить."
            }
        }
        // Keep a group together if one request still needs clarification.
        guard proposed.count == reminders.count else { return effects }
        if reminders.isEmpty && direct && !broken && !raw.contains("⚠️") && evidence(input,reminder:true) {
            // Compatibility for a text-only model which ignored the structured appendix.
            suggested = OmniTime.parse(command,chat:chat,now:started,calendar:calendar)
            if suggested == nil { effects.question = reply.contains("?") ? reply : "Когда напомнить?" }
        } else if reminders.isEmpty, let prior = previousRequest, !broken, !raw.contains("⚠️"),
                  command.range(of:#"(?i)^(?:(?:в|к|at)\s+)?(?:\d{1,2}:\d\d|(?:в|к|at)\s+\d{1,2})(?:\s+(?:утра|вечера|дня|ночи|am|pm))?[.!]?$"#,options:.regularExpression) != nil {
            suggested = OmniTime.parse(state.options.command(prior) + " " + command.trimmingCharacters(in:.punctuationCharacters),chat:chat,now:started,calendar:calendar)
            if suggested == nil { effects.question = reply.contains("?") ? reply : "Уточни, пожалуйста, о чём и когда напомнить." }
        }
        if let suggested { proposed.append(suggested) }
        guard !proposed.isEmpty else { return effects }
        guard proposed.allSatisfy({ $0.next > now }) else {
            effects.question = "Это время уже прошло. Когда напомнить?"
            return effects
        }
        let pending = state.reminders.filter { !$0.suggestion && !$0.done }
        for item in proposed {
            let key = OmniCapture.normalized(item.title)
            func same(_ candidate: OmniReminder) -> Bool {
                candidate.cadence == item.cadence && abs(candidate.next.timeIntervalSince(item.next)) < 60 &&
                OmniCapture.normalized(candidate.title) == key
            }
            if effects.added.contains(where:same) || effects.existing.contains(where:same) { continue }
            if let old = pending.first(where:same) { effects.existing.append(old) }
            else { effects.added.append(item) }
        }
        guard pending.count + effects.added.count <= 40 else {
            effects.added = []
            effects.existing = []
            effects.warning = "Недостаточно места. Можно запланировать до 40 напоминаний"
            effects.text = ""
            return effects
        }
        if !effects.added.isEmpty {
            state.reminders.removeAll { $0.suggestion && $0.chat == chat }
            state.reminders += effects.added
        }
        return effects
    }
}
