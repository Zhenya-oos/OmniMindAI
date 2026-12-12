import Foundation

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

    func search(query: String, apiKey: String) async throws -> (context: String, sources: [SearchSource]) {
        guard !apiKey.isEmpty else {
            throw NSError(domain: "Tavily", code: 401, userInfo: [NSLocalizedDescriptionKey: "Не задан Tavily API Key в настройках."])
        }

        let url = URL(string: "https://api.tavily.com/search")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 20

        let body = TavilyRequest(
            api_key: apiKey,
            query: query,
            search_depth: "advanced",
            include_answer: true,
            max_results: 4
        )
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, (200...299).contains(httpResponse.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? "Ошибка Tavily API"
            throw NSError(domain: "Tavily", code: 500, userInfo: [NSLocalizedDescriptionKey: errText])
        }

        let decoded = try JSONDecoder().decode(TavilyResponse.self, from: data)
        var formattedContext = "Актуальные данные из поиска в реальном времени (Tavily):\n"
        if let ans = decoded.answer, !ans.isEmpty {
            formattedContext += "Краткая сводка: \(ans)\n\n"
        }
        for (index, item) in decoded.results.enumerated() {
            formattedContext += "[\(index + 1)] \(item.title) (\(item.url)):\n\(item.snippet)\n\n"
        }
        return (formattedContext, decoded.results)
    }
}
