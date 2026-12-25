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
    static func normalized(_ query: String) -> String {
        var result = query.replacingOccurrences(of: #"(?i)айфон(?:ов|ы|а)?"#, with: "iPhone", options: .regularExpression)
        if result.lowercased().contains("iphone") {
            result = result.replacingOccurrences(of: #"(?i)\b(\d{2})\s*(?:pm|пм)\b"#, with: "$1 Pro Max", options: .regularExpression)
            result = result.replacingOccurrences(of: #"(?i)(?<!iPhone )\b(\d{2} Pro Max)\b"#, with: "iPhone $1", options: .regularExpression)
        }
        return result
    }
    static func researchQuery(_ query: String) -> String {
        let q = normalized(query)
        let lower = q.lowercased()
        if lower.range(of: #"\bios\b"#, options: .regularExpression) != nil,
           ["последн", "актуальн", "сейчас", "latest", "current"].contains(where: { lower.contains($0) }),
           !lower.contains("beta"), !lower.contains("бета") {
            return String((q + " Apple latest stable iOS release security updates").prefix(340))
        }
        return q
    }
    static func phoneModels(_ query: String) -> [String] {
        let q = normalized(query)
        let regex = try! NSRegularExpression(pattern: #"(?i)\biPhone\s+(\d{2})(?:\s+(?:Pro Max|Pro|Plus|Air))?\b"#)
        var seen = Set<String>()
        return regex.matches(in: q, range: NSRange(q.startIndex..., in: q)).compactMap { match in
            guard let range = Range(match.range, in: q) else { return nil }
            let item = String(q[range]); return seen.insert(item.lowercased()).inserted ? item : nil
        }
    }
    static func officialDomain(_ query: String) -> String? {
        let q = normalized(query).lowercased()
        if q.contains("iphone") || q.contains("apple") || q.contains("macbook") || q.contains("ipad") || q.range(of: #"\b(?:ios|ipados|macos|watchos|tvos|visionos)\b"#, options: .regularExpression) != nil { return "apple.com" }
        if q.contains("gemini") { return "ai.google.dev" }
        if q.contains("supabase") { return "supabase.com" }
        if q.contains("anymodel") { return "anymodel.org" }
        if q.contains("tavily") { return "tavily.com" }
        if q.contains("openai") || q.contains("chatgpt") { return "openai.com" }
        if q.contains("anthropic") || q.contains("claude") { return "anthropic.com" }
        if q.contains("android") { return "android.com" }
        if q.contains("github") { return "github.com" }
        if q.contains("microsoft") || q.contains("windows") { return "microsoft.com" }
        return nil
    }
    static func isOfficial(_ url: String, domain: String?) -> Bool {
        guard let domain, let host = URL(string: url)?.host?.lowercased() else { return false }
        return host == domain || host.hasSuffix("." + domain)
    }
    static func prefersOfficialOnly(_ query: String) -> Bool {
        let q = query.lowercased()
        return q.contains("официальн") || q.contains("official")
    }
    static func terms(_ text: String) -> Set<String> {
        let stop: Set<String> = ["сравни", "сравнение", "compare", "характеристик", "характеристики", "данные", "интернет", "интернете", "найди", "поиск", "search", "please", "пожалуйста", "расскажи", "сделай", "таблицу", "таблица", "таблице", "актуальные", "официальные", "источники", "сегодня", "последние", "сейчас", "latest", "current", "official", "sources", "with", "what", "about", "this", "that", "the", "and", "для", "как", "что", "это", "давай", "прямо", "здесь", "чате", "нужно", "делать", "отдельных", "файлов", "мне", "facts", "evidence", "research", "данных"]
        let normalized = text.lowercased().replacingOccurrences(of: "айфонов", with: "iphone").replacingOccurrences(of: "айфоны", with: "iphone").replacingOccurrences(of: "айфона", with: "iphone").replacingOccurrences(of: "айфон", with: "iphone")
        return Set(normalized.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { ($0.count >= 3 || ($0.count >= 2 && $0.allSatisfy(\.isNumber))) && !stop.contains($0) }.map { String($0.prefix(6)) })
    }
    static func relevance(query: String, title: String, url: String, snippet: String) -> Int {
        let anchors = terms(normalized(query))
        guard !anchors.isEmpty else { return 1 }
        let heading = terms(title + " " + url)
        let body = terms(snippet)
        let models = phoneModels(query)
        if !models.isEmpty {
            let all = (title + " " + url + " " + snippet).lowercased()
            guard all.contains("iphone") else { return 0 }
            let numbers = models.compactMap { $0.split(separator: " ").dropFirst().first.map(String.init) }
            guard numbers.contains(where: { n in all.range(of: "(?<![0-9])" + n + "(?![0-9])", options: .regularExpression) != nil }) else { return 0 }
        }
        let matches = anchors.intersection(heading).count
        let bodyMatches = anchors.intersection(body).count
        guard matches > 0 || bodyMatches >= min(2, anchors.count) else { return 0 }
        return matches * 3 + bodyMatches + (isOfficial(url, domain: officialDomain(query)) ? 12 : 0)
    }
}
