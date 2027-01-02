import Foundation

enum SearchQueryPolicy {
    static func retry(_ text:String) -> Bool {
        let q = text.lowercased().replacingOccurrences(of:"ё",with:"е")
        return navigation(q) || q.range(of:#"\b(?:еще раз|повтор[иь]|заново|перепроверь|проверь|again|retry|я включил[а]? поиск)\b"#,options:.regularExpression) != nil
    }
    static func navigation(_ text:String) -> Bool {
        let q = text.lowercased().replacingOccurrences(of:"ё",with:"е")
        let rest = q.replacingOccurrences(of:#"\b(?:я включил[а]? (?:веб[- ]?)?поиск|иди в (?:сеть|интернет)|в сети|в интернете|поищи|погугли|попробуй|повтори|поиск|заново|еще раз|давай|снова|пожалуйста|try again|search again|retry)\b"#,with:"",options:.regularExpression)
        return rest != q && rest.trimmingCharacters(in:.whitespacesAndNewlines.union(.punctuationCharacters)).isEmpty
    }
    private static func alternatives(_ text:String) -> Bool {
        text.range(of:#"(?i)\b(?:такое|подобное|аналогичное|похожее) приложение\b|\bприложени[еяй]\b.{0,65}(?:из коробки|такими же функциями)"#,options:.regularExpression) != nil
    }
    static func contextual(_ query: String, previous: [String], featureContext:String = "") -> String {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = q.lowercased()
        if navigation(q) {
            guard let index = previous.indices.suffix(6).reversed().first(where:{ !navigation(previous[$0]) }) else { return "" }
            let subject = previous[index]
            guard needsTopic(subject) || alternatives(subject) else { return "" }
            return contextual(subject,previous:Array(previous.prefix(index)),featureContext:featureContext)
        }
        if (alternatives(q) || lower.contains("приложени") && lower.contains("omnimind")), SearchIntentPolicy.needsSearch(q) {
            // Only known feature labels may be inherited from assistant turns.
            let evidence = (previous.suffix(3)+[q,featureContext]).joined(separator:" ").lowercased()
            let labels = ["ios","macos","android","windows","docx","xlsx","pptx","pdf","llm","html","webgl","swift","python"]
            var tags = labels.filter { evidence.range(of:"\\b"+$0+"\\b",options:.regularExpression) != nil }
            let features = [("график","charts"),("памят","memory"),("локальн","local models"),("экспорт","export"),("кодинг","coding"),("напоминан","reminders"),("изображен","image generation")]
            for (key,value) in features where evidence.contains(key) { tags.append(value) }
            if evidence.contains("omnimind") || evidence.contains("ai chat") || evidence.contains("чат-бот") || evidence.contains("ии-приложен") || evidence.contains("ии-чат") || tags.contains("llm") || evidence.contains("нейросет") {
                return "Поищи AI chat apps alternatives " + tags.joined(separator:" ")
            }
        }
        let presentation = #"^(?:давай\s+)?(?:прямо\s+)?(?:здесь|в чате|без файла|in chat|right here|no file)(?:[, .!?]+(?:в чате|здесь))?[ .!?]*$"#
        let reference = #"^(?:а\s+)?(?:подробнее|уточни|проверь|поищи|найди источники|перепроверь|more detail|verify|search again)(?:\s+(?:это|его|её|их|заново|ещё раз|пожалуйста|this|it|again))*[ .!?]*$"#
        let dateFollow = #"^(?:а\s+)?(?:на какую дату|на какой год|когда это было|когда вышла|когда вышел|when was that)[ .!?]*$"#
        let isPresentation = lower.range(of: presentation, options: .regularExpression) != nil
        let isReference = lower.range(of: reference, options: .regularExpression) != nil || lower.range(of: dateFollow, options: .regularExpression) != nil || isSourceFollowup(lower)
        guard isPresentation || isReference else { return q }
        // Walk only across consecutive refinements, never across a new topic/greeting.
        var topic: String?
        var inheritedOfficial = false
        for prior in previous.suffix(5).reversed() {
            let p = prior.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if isSourceFollowup(p) && prefersOfficialOnly(p) { inheritedOfficial = true }
            if isSourceFollowup(p) || p.range(of: reference, options: .regularExpression) != nil || p.range(of: dateFollow, options: .regularExpression) != nil || p.range(of: presentation, options: .regularExpression) != nil { continue }
            if needsTopic(prior) { topic = prior }
            break
        }
        guard let topic else { return q }
        if isPresentation { return String(topic.prefix(340)) }
        return String((String(topic.prefix(230)) + " " + q + (inheritedOfficial && !prefersOfficialOnly(q) ? " официальные источники" : "")).prefix(340))
    }
    private static func isSourceFollowup(_ text: String) -> Bool {
        text.range(of: #"(?i)^(?:а\s+)?(?:(?:может|можешь|можете|можно|не мог бы|could|can|would)\s*[, ]*\s*(?:ты\s+|вы\s+|you\s+)?)?(?:проверь|проверишь|проверите|проверить|перепроверь|перепроверишь|перепроверить|поищи|поищешь|поискать|посмотри|посмотришь|посмотреть|найди|найдёшь|найти|уточни|уточнишь|уточнить|сверь|сверить|verify|check|search)(?:\s+(?:это|информацию|данные|ещё раз|заново|it|again))?\s+(?:на|по|в|on|using|against)\s+(?:самом\s+|the\s+)?(?:официальн\w*|сайт\w*|первоисточник\w*|official|website|source)"#, options: .regularExpression) != nil
    }
    private static func needsTopic(_ text: String) -> Bool {
        text.count > 8 && SearchIntentPolicy.needsSearch(text)
    }
    static func dated(_ query: String, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        let lower = query.lowercased()
        guard lower.range(of: #"сегодня|вчера|завтра|сейчас|актуальн|последн|свеж|новым|новые|новых|latest|current|today|yesterday|tomorrow|recent|now"#, options: .regularExpression) != nil else { return query }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        let offset = lower.contains("вчера") || lower.contains("yesterday") ? -1 : lower.contains("завтра") || lower.contains("tomorrow") ? 1 : 0
        let day = calendar.date(byAdding: .day, value: offset, to: now) ?? now
        let fmt = DateFormatter(); fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.timeZone = timeZone; fmt.dateFormat = "yyyy-MM-dd"
        let date = fmt.string(from: day)
        return String(query.prefix(325)) + " " + date
    }
    static func newsRange(_ query: String) -> String? {
        let q = query.lowercased()
        guard q.range(of: #"новост|что произошло|breaking|\bnews\b"#, options: .regularExpression) != nil else { return nil }
        if q.range(of: #"сегодня|вчера|today|yesterday|breaking"#, options: .regularExpression) != nil { return "week" }
        if q.range(of: #"месяц|month"#, options: .regularExpression) != nil { return "month" }
        if q.range(of: #"год|year"#, options: .regularExpression) != nil { return nil }
        return "week"
    }
    static func freshnessBonus(query: String, published: String?, now: Date = Date()) -> Double {
        guard query.lowercased().range(of: #"сегодня|вчера|завтра|сейчас|актуальн|последн|свеж|новым|новые|новых|latest|current|today|yesterday|tomorrow|recent|now"#, options: .regularExpression) != nil,
              let published else { return 0 }
        guard let date = publicationDate(published) else { return 0 }
        let days = now.timeIntervalSince(date) / 86400
        if days < -2 { return -3 }
        if days < 14 { return 3 }
        if days < 90 { return 1.5 }
        return 0
    }
    static func needsFreshEvidence(_ query: String) -> Bool {
        query.lowercased().range(of: #"сегодня|вчера|завтра|сейчас|актуальн|последн|свеж|новым|новые|новых|latest|current|today|yesterday|tomorrow|recent|now"#, options: .regularExpression) != nil
    }
    static func publicationDate(_ raw: String) -> Date? {
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: raw) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: raw) { return date }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT: 0)
        for format in ["yyyy-MM-dd", "EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, d MMM yyyy HH:mm:ss Z", "dd MMM yyyy HH:mm:ss zzz"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: raw) { return date }
        }
        return nil
    }
    static func displayDate(_ raw: String) -> String? {
        guard let date = publicationDate(raw) else { return nil }
        let formatter = DateFormatter(); formatter.dateStyle = .medium; formatter.timeStyle = .none
        return formatter.string(from: date)
    }
    static func canonicalURL(_ raw: String) -> String? {
        guard let url = URL(string: raw), let host = url.host?.lowercased(), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.scheme = "https"; parts?.host = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        parts?.fragment = nil
        let items = parts?.queryItems?.filter { !$0.name.lowercased().hasPrefix("utm_") && !["fbclid", "gclid", "locale", "lang", "language"].contains($0.name.lowercased()) }.sorted { ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "") }
        parts?.queryItems = items?.isEmpty == false ? items : nil
        // Locale directories, not arbitrary path components or document identifiers.
        let path = (parts?.percentEncodedPath ?? "").replacingOccurrences(of: #"(?i)^/[a-z]{2}[-_][a-z]{2}(?=/)"#, with: "", options: .regularExpression)
        parts?.percentEncodedPath = path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        return parts?.string
    }
    static func normalized(_ query: String) -> String {
        var result = query.replacingOccurrences(of: #"(?i)самсунг(?:а|у|ом)?"#, with: "Samsung", options: .regularExpression).replacingOccurrences(of: #"(?i)андроид(?:а|у|ом)?"#, with: "Android", options: .regularExpression).replacingOccurrences(of: #"(?i)айфон(?:ов|ы|а)?"#, with: "iPhone", options: .regularExpression)
        if result.lowercased().contains("iphone") {
            result = result.replacingOccurrences(of: #"(?i)\b(\d{2})\s*(?:pm|пм)\b"#, with: "$1 Pro Max", options: .regularExpression)
            result = result.replacingOccurrences(of: #"(?i)(?<!iPhone )\b(\d{2} Pro Max)\b"#, with: "iPhone $1", options: .regularExpression)
        }
        return result
    }
    static func researchQuery(_ query: String) -> String {
        let q = normalized(query).replacingOccurrences(of:"Поищи AI chat apps alternatives",with:"AI chat apps alternatives")
        let lower = q.lowercased()
        if lower.range(of: #"\bios\b"#, options: .regularExpression) != nil,
           ["последн", "актуальн", "сейчас", "latest", "current"].contains(where: { lower.contains($0) }),
           !lower.contains("beta"), !lower.contains("бета") {
            return String((q + " Apple latest stable iOS release security updates").prefix(340))
        }
        return q
    }
    static func phoneModels(_ query: String) -> [String] {
        let q = normalized(query).replacingOccurrences(of:"Поищи AI chat apps alternatives",with:"AI chat apps alternatives")
        let regex = try! NSRegularExpression(pattern: #"(?i)\biPhone\s+(\d{2})(?:\s+(?:Pro Max|Pro|Plus|Air))?\b"#)
        var seen = Set<String>()
        return regex.matches(in: q, range: NSRange(q.startIndex..., in: q)).compactMap { match in
            guard let range = Range(match.range, in: q) else { return nil }
            let item = String(q[range]); return seen.insert(item.lowercased()).inserted ? item : nil
        }
    }
    static func officialDomain(_ query: String) -> String? {
        let q = normalized(query).lowercased()
        // Explicit website restrictions and known official domains are hints, not proof of relevance.
        if let match = q.range(of: #"(?i)(?:site:|https?://)([a-z0-9.-]+\.[a-z]{2,})(?=[/\s]|$)"#, options: .regularExpression) {
            let raw = String(q[match]).replacingOccurrences(of: "site:", with: "").replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: "")
            if !raw.isEmpty { return raw }
        }
        if q.contains("ai chat apps alternatives") { return nil }
        if q.contains("samsung") || q.contains("самсунг") || q.contains("galaxy") { return "samsung.com" }
        if q.contains("iphone") || q.contains("apple") || q.contains("macbook") || q.contains("ipad") || q.range(of: #"\b(?:ios|ipados|macos|watchos|tvos|visionos)\b"#, options: .regularExpression) != nil { return "apple.com" }
        if q.range(of: #"\bdesi\b"#, options: .regularExpression) != nil { return "desi.lbl.gov" }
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
    static func isCommunity(_ url: String) -> Bool {
        guard let u = URL(string: url), let host = u.host?.lowercased() else { return false }
        let labels = host.split(separator: ".")
        let segments = u.path.lowercased().split(separator: "/")
        return labels.contains(where: { ["community", "forum", "forums", "discussions"].contains(String($0)) }) || segments.contains(where: { ["community", "forum", "forums", "discussions", "questions"].contains(String($0)) })
    }
    static func isPrimaryCandidate(_ url: String, domain: String?) -> Bool {
        isOfficial(url, domain: domain) && !isCommunity(url)
    }
    static func prefersOfficialOnly(_ query: String) -> Bool {
        let q = query.lowercased()
        return q.contains("официальн") || q.contains("official")
    }
    static func terms(_ text: String) -> Set<String> {
        let stop: Set<String> = ["сравни", "сравнение", "compare", "характеристик", "характеристики", "данные", "интернет", "интернете", "найди", "поиск", "search", "please", "пожалуйста", "расскажи", "сделай", "таблицу", "таблица", "таблице", "актуальные", "официальные", "источники", "сегодня", "последние", "сейчас", "latest", "current", "official", "sources", "with", "what", "about", "this", "that", "the", "and", "для", "как", "что", "это", "давай", "прямо", "здесь", "чате", "нужно", "делать", "отдельных", "файлов", "мне", "facts", "evidence", "research", "данных", "какая", "какой", "какие", "какого", "версия", "версию", "последняя", "последний", "проверь", "заново", "уточни", "подробнее", "вчера", "завтра", "сайте", "сайт", "официальном", "официального", "официальный", "officially", "website", "информацию", "информация", "перепроверь", "поищи", "обновление", "там", "новым", "новые", "новых", "нового", "новой", "новое"]
        let normalized = text.lowercased().replacingOccurrences(of: "айфонов", with: "iphone").replacingOccurrences(of: "айфоны", with: "iphone").replacingOccurrences(of: "айфона", with: "iphone").replacingOccurrences(of: "айфон", with: "iphone")
        var result = Set(normalized.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { ($0.count >= 3 || ($0.count >= 2 && $0.allSatisfy(\.isNumber))) && !stop.contains($0) }.map { String($0.prefix(6)) })
        // Bilingual scientific / technical aliases, not provider/domain overrides.
        for (aliases, key) in [(["тёмн", "темн", "dark"], "dark"), (["энерг", "energy"], "energy"), (["праздн", "holiday", "celebr"], "holiday"), (["верси", "version", "release", "релиз"], "version"), (["обновл", "update", "firmware", "прошив"], "update")] {
            if aliases.contains(where: { normalized.contains($0) }) { result.insert(key) }
        }
        return result
    }
    static func retryTerms(_ query: String) -> String {
        let anchors = terms(query)
        return query.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { anchors.contains(String($0.lowercased().prefix(6))) }.joined(separator: " ")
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
        let combined = heading.union(body)
        if query.lowercased().contains("ai chat apps alternatives"),
           (title+" "+snippet).range(of:#"(?i)\b(?:ai|ии|llms?|gpt\w*|chatgpt|чат\w*|нейросет\w*|claude|chatbots?|assistant|gemini)\b"#,options:.regularExpression) == nil { return 0 }
        // A manufacturer alone is not evidence about the requested subject.
        let dimensions = anchors.intersection(["version", "update"])
        if !dimensions.isEmpty && dimensions.isDisjoint(with: combined) { return 0 }
        let modelTokens = anchors.filter { $0.range(of: #"^[a-z]{1,3}[0-9]{2,3}$"#, options: .regularExpression) != nil }
        if !modelTokens.isEmpty && modelTokens.isDisjoint(with: combined) { return 0 }
        let matches = anchors.intersection(heading).count
        let bodyMatches = anchors.intersection(body).count
        guard matches > 0 || bodyMatches >= min(2, anchors.count) else { return 0 }
        let acronymAnchors = Set(query.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 3 && $0.count <= 12 && $0 == $0.uppercased() && $0.range(of: #"[A-Z]"#, options: .regularExpression) != nil }.map { String($0.lowercased().prefix(6)) })
        let acronymHit = !acronymAnchors.subtracting(["api", "url", "http", "https", "html"]).isDisjoint(with: heading)
        guard anchors.intersection(combined).count >= min(2, anchors.count) || (acronymHit && matches > 0) else { return 0 }
        return matches * 3 + bodyMatches + (isPrimaryCandidate(url, domain: officialDomain(query)) ? 4 : 0)
    }
}
