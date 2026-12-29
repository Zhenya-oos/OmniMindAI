import Foundation

/// Explicit commands only: do not convert explanations into billable actions.
enum ChatToolPolicy {
    static func explanationOrNegative(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return t.range(of: #"^(?:а\s+)?(?:как|почему|объясни|расскажи|подскажи|научи|how|why|explain|tell me how)\b|\b(?:не\s+(?:нужно|надо|хочу|создавай|делай|переноси|перенести|сохраняй|экспортируй|выгружай)|без файл\w*|в чате|прямо здесь|no files?|in chat|do not|don['’]t)\b"#, options: .regularExpression) != nil
    }
    static func previousAnswerExport(_ text: String) -> Bool {
        let t = text.lowercased()
        guard !explanationOrNegative(t) else { return false }
        let action = t.range(of: #"\b(?:перенеси|перенести|переноси|экспорт\w*|сохрани|сохранить|выгрузи|оформи|преобразуй|запиши|собери|сделай|создай|convert|export|save|put|turn|make)\b"#, options: .regularExpression) != nil
        let reference = t.range(of: #"\b(?:ответ\w*|сообщени\w*|выше|предыдущ\w*|предпоследн\w*|этот текст|это|response|answer|above|previous|this text)\b"#, options: .regularExpression) != nil
        let transfer = t.range(of: #"\b(?:перенеси|перенести|переноси|экспортируй|сохрани|выгрузи|convert|export|save)\b"#, options: .regularExpression) != nil
        return action && (reference || (transfer && t.range(of: #"\b(?:разбор\w*|решени\w*|таблиц\w*|solution|table)\b"#, options: .regularExpression) != nil))
    }
    static func isTextFollowUp(_ text: String) -> Bool {
        let q = text.lowercased()
        return q.range(of: #"\b(?:посчитай|рассчитай|вычисли|объясни|расскажи|поясни|сравни|напиши|переведи|найди|поищи|формул\w*|пример\w*|ссылк\w*|источник\w*|ответ\w*|доказательств\w*|уравнени\w*|расч[её]т\w*|calculate|compute|explain|example|link|source|answer|compare|describe)\b"#, options: .regularExpression) != nil
    }
    static func isImageEdit(_ text: String, hasReference: Bool) -> Bool {
        guard hasReference, !isTextFollowUp(text) else { return false }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.range(of: #"(?i)^(?:а\s+)?(?:теперь\s+)?(?:пожалуйста[, ]+)?(?:отредактируй|редактируй|измени|добавь|убери|замени|edit|modify|add|remove|replace|сделай\s+[^\n]*(?:фон|цвет|ярче|темнее|светлее|реалистичнее|стиль)|make\s+[^\n]*(?:background|color|brighter|darker|realistic))\b"#, options: .regularExpression) != nil && t.range(of: #"(?i)\b(?:текст|код|таблицу|документ|файл|ответ|уравнение|формулу|расчёт|расчет|ссылку|источник|информацию|описание|объяснение|пример|text|code|table|document|answer|formula|link|source|explanation)\b"#, options: .regularExpression) == nil
    }
    /// A named ordinal refers to the whole ordered image history, not a sliding suffix.
    static func referenceIndex(_ text: String, count: Int) -> Int? {
        guard count > 0 else { return nil }
        let t = text.lowercased().replacingOccurrences(of: "ё", with: "е")
        for pattern in [#"(?:фото|картин\w*|изображени\w*|вариант\w*|image|photo|version)\s*(?:№|#|номер|number)?\s*(\d+)\b"#,
                        #"\b(\d+)(?:-?(?:е|ое|ю|ую|й|ый|ой|ий|st|nd|rd|th))?\s+(?:фото|картин|изображен|вариант|image|photo|version)"#] {
            let regex = try! NSRegularExpression(pattern: pattern)
            if let m = regex.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let r = Range(m.range(at: 1), in: t) {
                guard let n = Int(t[r]), (1...count).contains(n) else { return nil }
                return n - 1
            }
        }
        let words = ["перв", "втор", "трет", "четверт", "пят", "шест", "седьм", "восьм", "девят", "десят"]
        let english = ["first", "second", "third", "fourth", "fifth"]
        for (i, word) in words.enumerated() where t.range(of: "\\b" + word + #"\w*\s+(?:вариант|изображен|картин|фото)"#, options: .regularExpression) != nil { return i < count ? i : nil }
        for (i, word) in english.enumerated() where t.contains(word + " image") || t.contains(word + " version") { return i < count ? i : nil }
        if t.contains("предпоследн") || t.contains("second to last") { return count >= 2 ? count - 2 : nil }
        return count - 1
    }
}
