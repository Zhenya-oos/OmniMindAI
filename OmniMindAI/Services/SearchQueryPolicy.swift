import Foundation

enum SearchQueryPolicy {
    static func contextual(_ query: String, previous: [String]) -> String {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = q.lowercased()
        let follow = ["а теперь", "а что", "а как", "а если", "уточни", "подробнее", "прямо здесь", "в чате", "давай здесь", "давай прямо", "без файла", "не нужно делать", "what about", "and what", "in chat", "right here", "more detail", "no file", "compare them"]
        guard follow.contains(where: { lower.hasPrefix($0) || lower.contains($0) }), let topic = previous.reversed().first(where: { item in item.count > 12 && !follow.contains(where: { item.lowercased().hasPrefix($0) }) }) else { return q }
        // Presentation-only follow-up: retain the original factual subject.
        if ["в чате", "прямо здесь", "без файла", "не нужно делать", "in chat", "no file", "right here"].contains(where: { lower.contains($0) }) { return String(topic.prefix(340)) }
        return String((topic + " " + q).prefix(340))
    }
    static func terms(_ text: String) -> Set<String> {
        let stop: Set<String> = ["сравни", "сравнение", "compare", "характеристик", "характеристики", "данные", "интернет", "интернете", "найди", "поиск", "search", "please", "пожалуйста", "расскажи", "сделай", "таблицу", "таблица", "таблице", "актуальные", "официальные", "источники", "сегодня", "последние", "сейчас", "latest", "current", "official", "sources", "with", "what", "about", "this", "that", "the", "and", "для", "как", "что", "это", "давай", "прямо", "здесь", "чате", "нужно", "делать", "отдельных", "файлов", "мне", "facts", "evidence", "research", "данных"]
        let normalized = text.lowercased().replacingOccurrences(of: "айфонов", with: "iphone").replacingOccurrences(of: "айфоны", with: "iphone").replacingOccurrences(of: "айфона", with: "iphone").replacingOccurrences(of: "айфон", with: "iphone")
        return Set(normalized.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 3 && !stop.contains($0) }.map { String($0.prefix(6)) })
    }
    static func relevance(query: String, title: String, url: String, snippet: String) -> Int {
        let anchors = terms(query)
        guard !anchors.isEmpty else { return 1 }
        let heading = terms(title + " " + url)
        let body = terms(snippet)
        return anchors.intersection(heading).count * 3 + anchors.intersection(body).count
    }
}
