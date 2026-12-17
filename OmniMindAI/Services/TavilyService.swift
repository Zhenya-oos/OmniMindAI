import Foundation

enum TavilySearchDepth: String, CaseIterable, Identifiable {
    case basic = "basic"       // 1 кредит за запрос
    case advanced = "advanced" // 2 кредита за запрос

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .basic: return "1x"
        case .advanced: return "2x"
        }
    }

    var title: String {
        switch self {
        case .basic: return "Обычный (1x)"
        case .advanced: return "Глубокий (2x)"
        }
    }
}

final class TavilyService {
    static let shared = TavilyService()
    private init() {}

    struct TavilyRequest: Encodable {
        let api_key: String
        let query: String
        let search_depth: String
        let include_answer: Bool
        let max_results: Int
    }

    struct TavilyResponse: Decodable {
        let answer: String?
        let results: [SearchSource]
    }

    func shouldSkipSearch(for query: String) -> Bool {
        let cleaned = query
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))

        if cleaned.count < 4 { return true }

        let conversationalPhrases: Set<String> = [
            "привет", "здравствуй", "здравствуйте", "добрый день", "добрый вечер", "доброе утро",
            "спасибо", "благодарю", "ок", "окей", "понял", "понятно", "ясно", "хорошо", "отлично",
            "супер", "круто", "молодец", "да", "нет", "ага", "угу", "пока", "до свидания",
            "hi", "hello", "thanks", "thank you", "ok", "okay", "bye"
        ]
        return conversationalPhrases.contains(cleaned)
    }

    func search(
        query: String,
        apiKey: String,
        depth: TavilySearchDepth = .basic
    ) async throws -> (context: String, sources: [SearchSource]) {
        guard !apiKey.isEmpty else {
            throw NSError(domain: "Tavily", code: 401, userInfo: [NSLocalizedDescriptionKey: "Не задан Tavily API Key в настройках."])
        }

        if shouldSkipSearch(for: query) {
            return ("", [])
        }

        let url = URL(string: "https://api.tavily.com/search")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 18

        let body = TavilyRequest(
            api_key: apiKey,
            query: query,
            search_depth: depth.rawValue,
            include_answer: true,
            max_results: depth == .advanced ? 5 : 3
        )
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NSError(domain: "Tavily", code: 500, userInfo: [NSLocalizedDescriptionKey: "Нет ответа от Tavily API"])
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? "Ошибка Tavily API (HTTP \(httpResponse.statusCode))"
            throw NSError(domain: "HTTP", code: httpResponse.statusCode, userInfo: [NSLocalizedDescriptionKey: errText])
        }

        let decoded = try JSONDecoder().decode(TavilyResponse.self, from: data)
        var formattedContext = """
        Актуальные данные из поиска в реальном времени (Tavily, режим \(depth.title)):
        Важно: используй эти факты в ответе естественно, НЕ вставляй в текст квадратные скобки со ссылками вроде [1] или [2, 3], так как список источников отображается пользователю отдельным блоком под сообщением.

        """
        if let ans = decoded.answer, !ans.isEmpty {
            formattedContext += "Краткая сводка: \(ans)\n\n"
        }
        for (index, item) in decoded.results.enumerated() {
            formattedContext += "Источник \(index + 1) — \(item.title) (\(item.url)):\n\(item.snippet)\n\n"
        }
        return (formattedContext, decoded.results)
    }
}
