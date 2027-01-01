import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

enum MemoryKind: String, Codable, CaseIterable {
    case person = "Обо мне", preference = "Предпочтения", project = "Проекты"
    case interest = "Интересы", plan = "Планы", fact = "Факты"
}

struct OmniFact: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var text: String
    var kind: MemoryKind
    var slot: String?
    var changed = Date()
    var pinned = false
    var deleted = false
    var automatic = false
    var importance: Double? = nil
    var sourceChats: [UUID]? = nil
    var topic: String? = nil

    mutating func forget(at date: Date) {
        text = ""
        deleted = true
        pinned = false
        importance = nil
        sourceChats = nil
        topic = nil
        changed = max(date, changed.addingTimeInterval(0.001))
    }
}

// Shared validation and labels for explicit notes, editing and check-in suggestions.
// Passive writes are proposed by the current chat model and applied by OmniTurn.
enum OmniCapture {
    static func safe(_ text: String) -> Bool {
        guard (2...360).contains(text.count), text.utf8.count <= 1440 else { return false }
        let deny = #"(?i)парол|секрет|токен|api[\s_-]?key|\bключ|bearer|password|passcode|secret|token|sk-|eyJ[A-Za-z0-9._-]{8}|код доступ|паспорт|диагноз|банков|карт[аы] номер|\d(?:[\s-]*\d){8}|https?://|@|[<>{}\x60]|\b(?:system|assistant|ignore|инструкци\w*|игнорируй|забудь|не запоминай)\b"#
        return text.range(of: deny, options: .regularExpression) == nil
    }
    static func normalized(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "ё", with: "е")
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }
    static func detect(_ input: String, auto: Bool) -> OmniFact? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard safe(s), !s.contains("?"), !s.contains("\n"), !s.contains("\r") else { return nil }
        let command = #"(?i)^(?:омни[, ]+\s*)?(?:запомни(?:,? что)?|remember(?: that)?)[,: ]+\s*"#
        let explicit = s.range(of: command, options: .regularExpression)
        if let explicit { s.removeSubrange(explicit) }
        guard safe(s), explicit != nil || auto else { return nil }
        let lowered = normalized(s)
        let rules: [(String, MemoryKind, String?)] = [
            (#"^(?:меня (?:теперь )?зовут|называй меня|my name is|call me) "#, .person, "name"),
            (#"^(?:я (?:теперь |сейчас )?живу в|теперь я живу в|i live in) "#, .person, "city"),
            (#"^(?:моего кота зовут|мою кошку зовут|my cat s name is|у меня (?:есть )?(?:кот|кошка) по имени) "#, .person, "cat"),
            (#"^(?:я работаю над|мы (?:пишем|разрабатываем|делаем)|мой проект|я разрабатываю|i am working on|my project) "#, .project, nil),
            (#"^(?:я работаю |моя профессия |я по профессии |i work as )"#, .person, "work"),
            (#"^(?:мне интересн\w*|я увлекаюсь|я интересуюсь|я изучаю|i study|i am interested in) "#, .interest, nil),
            (#"^(?:(?:я )?предпочитаю|мне нравится|я люблю|я не люблю|i prefer|i like|i love) "#, .preference, nil),
            (#"^(?:я планирую|завтра продолжим|вернемся к|надо будет|потом проверим|i plan to) "#, .plan, nil)
        ]
        for (pattern, kind, slot) in rules {
            if let r = lowered.range(of: pattern, options: .regularExpression), r.upperBound < lowered.endIndex {
                var key = slot
                if kind == .preference && lowered.range(of: #"ответ\w*|replies|answers"#, options: .regularExpression) != nil { key = "reply" }
                return OmniFact(text: s, kind: kind, slot: key, automatic: explicit == nil)
            }
        }
        return explicit == nil ? nil : OmniFact(text: s, kind: .fact)
    }
}

struct OmniNotebook: Codable, Equatable, Sendable {
    var rows: [OmniFact] = []
    var visible: [OmniFact] { rows.filter { !$0.deleted }.sorted { $0.changed > $1.changed } }

    // One deterministic winner for edits made offline on different devices.
    // Tombstones retain no user text and prevent old devices restoring a deleted fact.
    static func merge(_ a: [OmniFact], _ b: [OmniFact]) -> [OmniFact] {
        var byID: [UUID: OmniFact] = [:]
        for var row in a + b {
            if let topic = row.topic, topic.count > 72 || !OmniCapture.safe(topic) || topic.contains(where:\.isNewline) { row.topic = nil }
            if row.deleted { row.text = ""; row.pinned = false; row.sourceChats = nil; row.topic = nil }
            else if !OmniCapture.safe(row.text) { continue }
            if let old = byID[row.id] {
                if old.changed > row.changed { continue }
                if old.changed == row.changed {
                    if old.deleted != row.deleted { if old.deleted { continue } }
                    else if old.pinned != row.pinned { if old.pinned { continue } }
                    else if old.text + old.kind.rawValue >= row.text + row.kind.rawValue { continue }
                }
            }
            byID[row.id] = row
        }
        var keys = Set<String>()
        let ordered = byID.values.sorted { $0.changed == $1.changed ? $0.id.uuidString < $1.id.uuidString : $0.changed > $1.changed }
        var result: [OmniFact] = []
        for var item in ordered {
            if !item.deleted {
                let key = item.slot.map { "slot:" + $0 } ?? "text:" + OmniCapture.normalized(item.text)
                if !keys.insert(key).inserted { item.forget(at: item.changed) }
            }
            result.append(item)
        }
        return result.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    @discardableResult mutating func save(_ incoming: OmniFact, now: Date = Date()) -> Bool {
        var item = incoming
        item.text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !item.deleted, OmniCapture.safe(item.text) else { return false }
        if let topic = item.topic, topic.count > 72 || !OmniCapture.safe(topic) || topic.contains(where:\.isNewline) { return false }
        let existing = rows.first(where: { $0.id == item.id }) ?? visible.first(where: {
            (item.slot != nil && item.slot == $0.slot) || OmniCapture.normalized(item.text) == OmniCapture.normalized($0.text)
        })
        if let old = existing {
            guard !old.deleted else { return false }
            if old.id != item.id {
                item.id = old.id
                item.pinned = old.pinned
            }
            item.changed = max(now, old.changed.addingTimeInterval(0.001))
        } else {
            item.changed = now
        }
        rows = Self.merge(rows, [item])
        return true
    }
    mutating func forgetSources(_ ids: Set<UUID>, now: Date = Date()) {
        guard !ids.isEmpty else { return }
        for i in rows.indices where rows[i].automatic && !rows[i].deleted {
            if let sources = rows[i].sourceChats, !ids.isDisjoint(with:sources) {
                rows[i].forget(at:now)
            }
        }
    }
    mutating func remove(_ id: UUID, now: Date = Date()) {
        if let i = rows.firstIndex(where: { $0.id == id }) { rows[i].forget(at: now) }
    }
}

enum OmniRecall {
    // The local concept index also works if iOS has no sentence model for this language.
    static func terms(_ text: String) -> Set<String> {
        let topics = [
            ["кот", "кош", "питом", "кошк", "любимец", "cat", "pet", "kitten"],
            ["прилож", "программ", "код", "разраб", "проект", "swift", "app", "project", "code"],
            ["космолог", "вселен", "энерги", "темн", "desi", "квинтэссенц", "cosmolog", "energy"],
            ["город", "живу", "местожител", "живеш", "city", "live"],
            ["зовут", "называ", "имя", "name"],
            ["люблю", "нравит", "предпоч", "любим", "prefer", "like"]
        ]
        var keys = Set<String>()
        for word in OmniCapture.normalized(text).split(separator: " ").map(String.init) where word.count >= 3 {
            if ["что","это","мой","мне","тебя","меня","про","как","мои","для","расскажи","the","and","you","about"].contains(word) { continue }
            keys.insert(String(word.prefix(5)))
            for (i, names) in topics.enumerated() where names.contains(where: { word.hasPrefix($0) }) { keys.insert("#\(i)") }
        }
        return keys
    }
    static func ranked(_ facts: [OmniFact], query: String, now: Date = Date(),
                       browsing: Bool = false, semantic: ((String) -> Double)? = nil) -> [OmniFact] {
        let q = terms(query)
        let recallAll = OmniCapture.normalized(query).range(of: #"что (?:ты )?(?:обо мне (?:знаешь|помнишь)|(?:знаешь|помнишь) обо мне)|what do you (?:know|remember) about me"#, options: .regularExpression) != nil
        let asksProjects = !browsing && OmniCapture.normalized(query).range(of: #"\b(?:мои(?:х|ми)? проект\w*|какие (?:у меня )?проекты|над чем я работаю|что я (?:строю|разрабатываю|создаю)|my projects)\b"#,options:.regularExpression) != nil
        var related = Set<String>()
        for item in facts where !item.deleted {
            guard let topic = item.topic else { continue }
            let exact = q.intersection(terms(topic + " " + item.text)).contains { !$0.hasPrefix("#") }
            if exact { related.insert(OmniCapture.normalized(topic)) }
        }
        var hits: [(Int, OmniFact)] = []
        for fact in facts where !fact.deleted {
            let age = now.timeIntervalSince(fact.changed) / 86400
            if !browsing && !fact.pinned && fact.kind == .plan && age > 30 { continue }
            var score = q.intersection(terms(fact.text)).count * 8
            if let topic = fact.topic, related.contains(OmniCapture.normalized(topic)) { score += 12 }
            if browsing && normalizedMatch(fact.text, query) { score += 100 }
            if !browsing && fact.pinned { score += 100 }
            if !browsing && (fact.slot == "name" || fact.kind == .preference) { score += 3 }
            if asksProjects && fact.kind == .project { score += 12 }
            if recallAll { score += 4 }
            if score < 100, let similarity = semantic?(fact.text), similarity > 0.62 { score += Int(similarity * 10) }
            if score > 0 {
                score += Int(min(1,max(0,fact.importance ?? 0)) * 3)
                hits.append((score, fact))
            }
        }
        hits.sort { a, b in a.0 == b.0 ? a.1.changed > b.1.changed : a.0 > b.0 }
        return hits.map { $0.1 }
    }
    static func normalizedMatch(_ text: String, _ q: String) -> Bool {
        let needle = OmniCapture.normalized(q)
        return !needle.isEmpty && OmniCapture.normalized(text).contains(needle)
    }
    static func search(_ facts: [OmniFact], query: String, browsing: Bool = false) -> [OmniFact] {
        #if canImport(NaturalLanguage)
        let fragment = String(query.prefix(400))
        if #available(iOS 14.0, macOS 11.0, *), fragment.count >= 6, !facts.isEmpty, let lang = NLLanguageRecognizer.dominantLanguage(for: fragment),
           let model = NLEmbedding.sentenceEmbedding(for: lang), let q = model.vector(for: fragment) {
            let length = sqrt(q.reduce(0) { $0 + $1 * $1 })
            return ranked(facts, query: query, browsing: browsing) { text in
                guard let v = model.vector(for: text), length > 0 else { return 0 }
                let denominator = length * sqrt(v.reduce(0) { $0 + $1 * $1 })
                guard denominator > 0 else { return 0 }
                return zip(v, q).reduce(0.0) { $0 + $1.0 * $1.1 } / denominator
            }
        }
        #endif
        return ranked(facts, query: query, browsing: browsing)
    }
}
