import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Exercise the real network request and result pipeline against a deterministic local response.
private final class FixtureProtocol: URLProtocol {
    static var requests: [[String: Any]] = []
    static var fixture: Data = Data()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var payload = request.httpBody
        if payload == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 4096), data = Data()
            while stream.hasBytesAvailable {
                let n = stream.read(&bytes, maxLength: bytes.count)
                guard n > 0 else { break }
                data.append(contentsOf: bytes.prefix(n))
            }
            payload = data
        }
        if let payload, let object = try? JSONSerialization.jsonObject(with: payload) as? [String: Any] { Self.requests.append(object) }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type":"application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.fixture)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct Update36RC2Tests {
    static func main() async throws {
        let old = "Какая последняя версия iOS?"
        let science = "А что известно по последним данным DESI о тёмной энергии?"
        let holiday = "А сегодня праздник?"
        precondition(SearchQueryPolicy.contextual(science, previous: [old]) == science)
        precondition(SearchQueryPolicy.contextual(holiday, previous: [old]) == holiday)
        precondition(SearchQueryPolicy.contextual("А что такое энтропия?", previous: [old]) == "А что такое энтропия?")
        precondition(SearchQueryPolicy.contextual("Проверь заново", previous: [old, science]).hasPrefix(science))
        precondition(SearchQueryPolicy.contextual("Подробней о кошках", previous: [old]) == "Подробней о кошках")
        precondition(SearchQueryPolicy.contextual("А на какую дату?", previous: [old, science]).hasPrefix(science))
        precondition(SearchQueryPolicy.officialDomain(science) == "desi.lbl.gov")
        precondition(SearchQueryPolicy.officialDomain(holiday) == nil)
        precondition(SearchIntentPolicy.needsSearch(holiday))
        precondition(SearchIntentPolicy.needsSearch(science))
        precondition(!SearchIntentPolicy.needsSearch("Привет, сегодня отличный день!"))
        precondition(!SearchIntentPolicy.needsSearch("Напиши стих про сегодняшний праздник"))
        precondition(!SearchIntentPolicy.needsSearch("Не ищи, какая последняя версия iOS?"))
        let now = ISO8601DateFormatter().date(from: "2026-12-25T23:10:00Z")!
        let tz = TimeZone(secondsFromGMT: 3 * 3600)!
        precondition(SearchQueryPolicy.dated(holiday, now: now, timeZone: tz).hasSuffix("2026-12-26"))
        precondition(SearchQueryPolicy.dated("Вчера был праздник?", now: now, timeZone: tz).hasSuffix("2026-12-25"))
        precondition(SearchQueryPolicy.dated("Что такое гравитация?", now: now, timeZone: tz) == "Что такое гравитация?")
        precondition(SearchQueryPolicy.newsRange("Новости сегодня") == "week")
        precondition(SearchQueryPolicy.newsRange("Последняя версия iOS") == nil)
        precondition(SearchQueryPolicy.freshnessBonus(query: old, published: "2026-12-24", now: now) > SearchQueryPolicy.freshnessBonus(query: old, published: "2024-12-24", now: now))
        precondition(SearchQueryPolicy.relevance(query: science, title: "DESI results on dark energy", url: "https://desi.lbl.gov/results", snippet: "Dark energy constraints") > 0)
        precondition(SearchQueryPolicy.relevance(query: science, title: "Apple security releases", url: "https://support.apple.com/ios", snippet: "Latest iOS version") == 0)
        precondition(AnyModelCatalog.paid == [AnyModelCatalog.sol, AnyModelCatalog.claude])
        precondition(!AnyModelCatalog.text.contains(AnyModelCatalog.ultra))
        precondition(AnyModelCatalog.title(AnyModelCatalog.ultra) == "Nemotron 3 Ultra")
        precondition(AnyModelCatalog.title(AnyModelCatalog.claude) == "Claude Haiku 5.5")
        let catalog = Data(#"{"data":[{"id":"am/nemotron-3-ultra-550b-a55b"},{"id":"cc/claude-haiku-5-5"},{"id":"am/free"},{"id":"unknown/paid"}]}"#.utf8)
        let approved = try AnyModelCatalog.decodeTextCatalog(catalog)
        precondition(Set(approved) == ["am/free", AnyModelCatalog.claude])
        precondition((try? AnyModelCatalog.decodeTextCatalog(Data(#"{"data":[]}"#.utf8))) == nil)
        precondition((try? AnyModelCatalog.decodeTextCatalog(Data(#"{"error":"expired"}"#.utf8))) == nil)
        precondition(AnyModelCatalog.isFreeRouter("openrouter/free"))
        precondition(AnyModelCatalog.isFreeRouter("google/gemma-3-27b-it:free"))
        precondition(!AnyModelCatalog.isFreeRouter("openai/gpt-4o"))
        precondition(ChatMediaCommand.imagePrompt("Нарисуй кота на Марсе") == "кота на Марсе")
        precondition(ChatMediaCommand.imagePrompt("Сгенерируй изображение: закат") == "закат")
        precondition(ChatMediaCommand.imagePrompt("Generate an image of Mars") == "of Mars")
        precondition(ChatMediaCommand.imagePrompt("Как сгенерировать изображение?") == nil)
        precondition(ChatMediaCommand.imagePrompt("Объясни, как работает /image") == nil)
        precondition(ChatMediaCommand.imagePrompt("Нарисуй как сделать это") == nil)
        precondition(MarkdownTextPolicy.prepareMessage("- один\n> цитата") == "• один\n│ цитата")
        precondition(MarkdownTextPolicy.prepareMessage("**$w=-1$**") == "$w=-1$")
        precondition(MarkdownTextPolicy.prepareMessage(#"**Параметр \(w=-1\)**"#) == #"Параметр \(w=-1\)"#)
        precondition(MarkdownTextPolicy.prepareMessage("`**$w=-1$**`") == "`**$w=-1$**`")
        precondition(MarkdownTextPolicy.prepareMessage("```swift\n- a\n> b\n```") == "```swift\n- a\n> b\n```")
        precondition(CitationMarkup.historicalText("Ответ [1] и [2, 3]. `a[1]`") == "Ответ  и . `a[1]`")
        precondition(AssistantContext.searchStatus(hasResults: true, attempted: true).contains("выполнен"))
        precondition(AssistantContext.searchStatus(hasResults: false, attempted: true).contains("не дал"))
        precondition(AssistantContext.searchStatus(hasResults: false, attempted: false).contains("не выполнялся"))
        // Real service, mocked upstream results: old Apple results cannot leak into a science search.
        FixtureProtocol.fixture = Data(#"{"results":[{"title":"Apple security releases","url":"https://support.apple.com/ios","content":"latest version iOS","score":0.95},{"title":"DESI dark energy results","url":"https://desi.lbl.gov/results?utm_source=x","content":"DESI dark energy constraints","score":0.9,"published_date":"2026-12-20"},{"title":"DESI dark energy results","url":"https://desi.lbl.gov/results","content":"duplicate","score":0.9}]}"#.utf8)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FixtureProtocol.self]
        let session = URLSession(configuration: config)
        let service = TavilyService(session: session)
        let result = try await service.search(query: science, apiKey: "fixture-key", depth: .basic)
        precondition(result.sources.count == 1, "Expected one deduplicated relevant source: \(result.sources)")
        precondition(result.sources[0].citationIndex == 1 && result.sources[0].publishedDate == "2026-12-20")
        precondition(result.context.contains("DESI") && !result.context.contains("Apple"))
        precondition(FixtureProtocol.requests.count == 1, "Relevant first batch must spend only one search call")
        let request = FixtureProtocol.requests[0]
        precondition(request["include_domains_mode"] as? String == "prefer")
        precondition(request["include_domains"] as? [String] == ["desi.lbl.gov"])
        precondition(request["include_published_date"] as? Bool == true)
        FixtureProtocol.requests = []
        FixtureProtocol.fixture = Data(#"{"results":[]}"#.utf8)
        let empty = try await service.search(query: holiday, apiKey: "fixture-key", depth: .basic)
        precondition(empty.sources.isEmpty && empty.context.isEmpty)
        precondition(FixtureProtocol.requests.count == 2 && FixtureProtocol.requests[0]["include_domains"] == nil)
        let noSearch = try await service.search(query: "Привет", apiKey: "fixture-key", depth: .basic)
        precondition(noSearch.sources.isEmpty && FixtureProtocol.requests.count == 2)
        session.invalidateAndCancel()
        print("Update 3.6 RC2: 56 checks passed (including mocked Tavily request/response)")
    }
}
