import Foundation

/// Scoped to the current conversation. No model request or cross-chat search.
struct AnswerExport: Identifiable {
    let id = UUID()
    let sessionID: UUID
    let format: ExportFileFormat
    let candidates: [UUID]

    enum Match: Equatable { case exact(Int), choose, missing }

    private static func normalized(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "ё", with: "е")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func canExport(_ message: ChatMessage) -> Bool {
        guard message.role == .assistant, message.imageGenerationPrompt == nil else { return false }
        let text = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text != "...", text != "…", !text.hasPrefix("⚠️") else { return false }
        if text.range(of: #"^(?:Документ |PDF[- ]файл |Файл ).*создан из ответа №\d+\.$"#, options: .regularExpression) != nil { return false }
        if text.hasPrefix("Документ ") && (text.hasSuffix(" создан из предыдущего ответа.") ||
            text.contains(" создан из ответа №")) { return false }
        return true
    }

    static func format(for input: String, explicit: ExportFileFormat?, history: [ChatMessage]) -> ExportFileFormat? {
        let t = normalized(input)
        guard !ChatToolPolicy.explanationOrNegative(t) else { return nil }
        if let recent = history.last, recent.role == .assistant {
            if let next = shortFormat(t), canExport(recent) || recent.generatedDocuments?.isEmpty == false { return next }
            if ["и этот тоже","этот тоже","и это тоже"].contains(t.trimmingCharacters(in: .punctuationCharacters)),
               canExport(recent) || recent.generatedDocuments?.isEmpty == false {
                return history.suffix(6).reversed().compactMap { $0.generatedDocuments?.last?.format }.first(where: { $0 != .zip })
            }
        }
        if let explicit {
            return ChatToolPolicy.previousAnswerExport(t) ? explicit : nil
        }
        // Only a direct continuation may inherit a format. Ignore old files in unrelated chats.
        guard t.range(of: #"^(?:а\s+)?(?:теперь\s+)?(?:так\s*же|то\s+же(?:\s+самое)?|аналогично|сделай\s+так\s*же|перенеси|переноси|выгрузи|экспортируй|сохрани|do the same|same)\b"#, options: .regularExpression) != nil,
              t.range(of: #"\b(?:ответ\w*|разбор\w*|решени\w*|предыдущ\w*|предпоследн\w*|перв\w*|втор\w*|трет\w*|таблиц\w*|этот текст|answer|solution|response)\b"#, options: .regularExpression) != nil ||
              ["переноси","перенеси","экспортируй"].contains(t.trimmingCharacters(in: .punctuationCharacters)),
              let recent = history.last, recent.role == .assistant else { return nil }
        if let direct = recent.generatedDocuments?.last?.format { return direct }
        // A short confirmation after a model promised the file in an older build.
        if ["переноси","перенеси","экспортируй"].contains(t.trimmingCharacters(in: .punctuationCharacters)),
           recent.content.lowercased().range(of: #"перенес|экспорт|документ|файл"#, options: .regularExpression) != nil {
            return history.suffix(6).reversed().compactMap { $0.generatedDocuments?.last?.format }.first
        }
        return nil
    }

    private static func capture(_ pattern: String, _ text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[r])
    }

    private static func shortFormat(_ t: String) -> ExportFileFormat? {
        guard let name = capture(#"^(?:(?:а|и|если можно|теперь|то|тоже|пожалуйста|также|ещё|еще|это же|этот же|в|в формате)[,\s]+)+(pdf|пдф|пдф-файл|word|ворд|docx|excel|xlsx|pptx|powerpoint)(?:[,\s]+пожалуйста)?[.!?]*$"#, t) else { return nil }
        switch name {
        case "word", "ворд", "docx": return .docx
        case "excel", "xlsx": return .xlsx
        case "pptx", "powerpoint": return .pptx
        default: return .pdf
        }
    }

    static func match(_ input: String, answers: [ChatMessage], recent: ChatMessage? = nil) -> Match {
        guard !answers.isEmpty else { return .missing }
        let t = normalized(input)
        func at(_ index: Int) -> Match { answers.indices.contains(index) ? .exact(index) : .missing }
        if shortFormat(t) != nil || ["и этот тоже","этот тоже","и это тоже"].contains(t.trimmingCharacters(in: .punctuationCharacters)) {
            if let recent, recent.generatedDocuments?.isEmpty == false, !canExport(recent) {
                guard let n = capture(#"из ответа №(\d+)\."#, recent.content).flatMap({ Int($0) }), n > 0 else { return .choose }
                return at(n - 1)
            }
            return at(answers.count - 1)
        }
        func unique(_ matches: [Int]) -> Match { matches.count == 1 ? .exact(matches[0]) : .choose }
        if let quote = capture(#"[«“"]([^»”"]+)[»”"]"#, t) {
            return unique(answers.indices.filter { normalized(answers[$0].content).contains(quote) })
        }
        if t.range(of: #"\b(?:оба|все ответы|все сообщения|несколько ответов|both answers|all answers)\b"#, options: .regularExpression) != nil { return .choose }
        if t.contains("предпоследн") || t.contains("second to last") || t.contains("second-to-last") { return at(answers.count - 2) }
        let number = capture(#"(?:ответ\w*|сообщени\w*|answer|message)\s*(?:№|#|номер|number)?\s*(\d+)\b"#, t)
            ?? capture(#"\b(\d+)(?:-?(?:й|ый|ой|ий|ое|е|st|nd|rd|th))?\s+(?:ответ|сообщени|answer|message)"#, t)
        let ordinal = capture(#"\b(первый|первое|второй|второе|третий|третье|четвертый|четвертое|пятый|пятое|шестой|шестое|седьмой|седьмое|восьмой|восьмое|девятый|девятое|десятый|десятое|first|second|third|fourth|fifth|sixth|seventh|eighth|ninth|tenth)\b"#, t)
        let words = [["первый","первое","first"],["второй","второе","second"],["третий","третье","third"],
                     ["четвертый","четвертое","fourth"],["пятый","пятое","fifth"],["шестой","шестое","sixth"],
                     ["седьмой","седьмое","seventh"],["восьмой","восьмое","eighth"],["девятый","девятое","ninth"],["десятый","десятое","tenth"]]
        if let n = number.map({ Int($0) ?? 0 }) ?? ordinal.flatMap({ word in words.firstIndex(where: { $0.contains(word) }) }).map({ $0 + 1 }) {
            guard n > 0 else { return .missing }
            return at(t.contains("с конца") || t.contains("from last") ? answers.count - n : n - 1)
        }
        if t.range(of: #"\b(?:разбор\w*|решени\w*|задач\w*|solution|derivation)\b"#, options: .regularExpression) != nil {
            let hits = answers.indices.filter { index in
                let s = normalized(answers[index].content)
                return s.range(of: #"\b(?:разбор\w*|решени\w*|задач\w*|solution|derivation)\b"#, options: .regularExpression) != nil ||
                    (s.contains("=") && (s.contains("$") || s.contains("\\[") || s.contains("\\(")))
            }
            return unique(hits)
        }
        if t.range(of: #"\b(?:таблиц\w*|table)\b"#, options: .regularExpression) != nil {
            return unique(answers.indices.filter { answers[$0].content.contains("|") })
        }
        if t.range(of: #"\b(?:ответ\w* (?:про|о|об|где|с|по)|на тему|в котором|сообщение где|about|containing|конкретн\w*|одиннадцат\w*|двенадцат\w*)\b"#, options: .regularExpression) != nil { return .choose }
        if t.range(of: #"\b(?:последн\w*|предыдущ\w*|этот|это|выше|last|previous|this|above)\b"#, options: .regularExpression) != nil {
            return at(answers.count - 1)
        }
        return answers.count == 1 ? .exact(0) : .choose
    }
}
