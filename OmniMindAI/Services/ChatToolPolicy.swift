import Foundation

/// Explicit commands only: do not convert explanations into billable actions.
enum ChatToolPolicy {
    static func previousAnswerExport(_ text: String) -> Bool {
        let t = text.lowercased()
        guard t.range(of: #"^(?:как|почему|объясни|не\s|how|why|explain|don't|do not)\b"#, options: .regularExpression) == nil else { return false }
        return t.range(of: #"(?:перенеси|перенести|экспорт|сохрани|сохранить|выгрузи|оформи|преобразуй|convert|export|save|put|turn)"#, options: .regularExpression) != nil && t.range(of: #"(?:ответ|выше|предыдущ|этот текст|\bэто\b|response|answer|above|previous|this text)"#, options: .regularExpression) != nil && t.range(of: #"(?i)\b(?:первый|второй|третий|first|second|third)\b"#, options: .regularExpression) == nil
    }
    static func isImageEdit(_ text: String, hasReference: Bool) -> Bool {
        guard hasReference else { return false }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.range(of: #"(?i)^(?:а\s+)?(?:теперь\s+)?(?:пожалуйста[, ]+)?(?:отредактируй|редактируй|измени|добавь|убери|замени|edit|modify|add|remove|replace|сделай\s+[^\n]*(?:фон|цвет|ярче|темнее|светлее|реалистичнее|стиль)|make\s+[^\n]*(?:background|color|brighter|darker|realistic))\b"#, options: .regularExpression) != nil && t.range(of: #"(?i)\b(?:текст|код|таблицу|документ|файл|ответ|уравнение|формулу|расчёт|расчет|ссылку|источник|информацию|описание|объяснение|пример|text|code|table|document|answer|formula|link|source|explanation)\b"#, options: .regularExpression) == nil
    }
    /// A named ordinal refers to the whole ordered image history, not a sliding suffix.
    static func referenceIndex(_ text: String, count: Int) -> Int? {
        guard count > 0 else { return nil }
        let t = text.lowercased()
        let words = ["перв", "втор", "трет", "четвёрт", "пят", "шест", "седьм", "восьм", "девят", "десят"]
        let english = ["first", "second", "third", "fourth", "fifth"]
        for (i, word) in words.enumerated() where t.range(of: "\\b" + word + #"\w*\s+(?:вариант|изображен|картин|фото)"#, options: .regularExpression) != nil { return i < count ? i : nil }
        for (i, word) in english.enumerated() where t.contains(word + " image") || t.contains(word + " version") { return i < count ? i : nil }
        if t.contains("предпоследн") || t.contains("second to last") { return count >= 2 ? count - 2 : nil }
        return count - 1
    }
}
