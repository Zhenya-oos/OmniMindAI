import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
final class MockSearch: URLProtocol {
    static var requests: [[String:Any]] = []
    static var responses: [Data] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    // URL loading may expose the POST payload as a stream on macOS.
    static func payload(_ request: URLRequest) -> Data? {
        if let data = request.httpBody, !data.isEmpty { return data }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var bytes = [UInt8](repeating: 0, count: 4096)
        var data = Data()
        while true {
            let count = stream.read(&bytes, maxLength: bytes.count)
            if count < 0 { return nil }
            if count == 0 { return data }
            data.append(contentsOf: bytes.prefix(count))
        }
    }
    override func startLoading() {
        guard let data = Self.payload(request),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String:Any] else {
            preconditionFailure("MockSearch: missing or unreadable Tavily request JSON")
        }
        Self.requests.append(object)
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.responses.removeFirst()); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
@main struct Tests {
    static func main() async throws {
        var n = 0
        func check(_ value: @autoclosure () -> Bool, _ message: String) { precondition(value(), message); n += 1 }
        func row(_ id: String, _ cost: String = "0", output: [String] = ["text"]) -> [String:Any] {
            ["id":id,"architecture":["input_modalities":["text","image"],"output_modalities":output],"pricing":["prompt":cost,"completion":cost]]
        }
        let ids = ModelCatalogPolicy.routerIDs([row("baidu/ernie-5.5-flash-preview:free"),row("baidu/ernie-5.5-flash-preview","0.1"),row("new-vendor/model","0.2"),row("new-vendor/model","0.2"),row("new-vendor/bad:free","0.1"),row("openrouter/free","0.1"),row("new-vendor/media",output:["image"])])
        check(ids == ["baidu/ernie-5.5-flash-preview:free","baidu/ernie-5.5-flash-preview","new-vendor/model"],"dynamic catalog, exact dedup, paid not mislabeled free")
        check(ModelCatalogPolicy.vendorKey("~recursive") == "recursive","alias")
        check(ModelCatalogPolicy.vendorKey("~z-ai") == ModelCatalogPolicy.vendorKey("Zhipu"),"alias")
        let topic = "Какая последняя версия Android для Samsung Galaxy S26?"
        let follow = "Может ты проверишь на официальном сайте Samsung? Я уверен, что там скажут точнее"
        let resolved = SearchQueryPolicy.contextual(follow, previous: [topic])
        check(resolved.contains("Galaxy S26") && resolved.contains(follow),"subject preserved")
        check(SearchQueryPolicy.officialDomain(resolved) == "samsung.com","manufacturer before Android")
        check(SearchQueryPolicy.contextual("Проверь заново", previous: [topic,follow]).contains("официальные источники"),"official refinement persists")
        check(SearchQueryPolicy.contextual("Что такое энтропия?", previous:[topic]) == "Что такое энтропия?","new topic")
        check(SearchQueryPolicy.contextual("Проверь на официальном сайте", previous:[topic,"Спасибо"]) == "Проверь на официальном сайте","do not resurrect old topic")
        check(SearchQueryPolicy.relevance(query:resolved,title:"Samsung проверка подлинности телевизора",url:"https://samsung.com/tv/verify",snippet:"Проверка Samsung TV") == 0,"irrelevant official")
        check(SearchQueryPolicy.relevance(query:resolved,title:"Galaxy S26 software update Android version",url:"https://samsung.com/support",snippet:"Samsung Galaxy S26 firmware update Android version") > 0,"relevant official")
        check(SearchQueryPolicy.canonicalURL("https://support.apple.com/en-us/123456?utm_source=a") == SearchQueryPolicy.canonicalURL("https://support.apple.com/ru-ru/123456"),"localized copies")
        check(SearchQueryPolicy.canonicalURL("https://support.apple.com/en-us/123456") != SearchQueryPolicy.canonicalURL("https://support.apple.com/en-us/123457"),"distinct documents")
        check(SearchQueryPolicy.publicationDate("Mon, 14 Dec 2026 10:00:00 GMT") != nil,"RFC date")
        check(SearchQueryPolicy.publicationDate("2026-12-14T10:00:00.123Z") != nil,"fractional ISO")
        check(ChatMediaCommand.imagePrompt("Омни, нарисуй кота") == "кота","vocative")
        check(ChatMediaCommand.imagePrompt("Давай нарисуй кота") == "кота","natural request")
        check(ChatMediaCommand.imagePrompt("Хочу картинку кота") == "кота","desire")
        check(ChatMediaCommand.imagePrompt("Could you draw a cat?") == "cat?","English polite")
        check(ChatMediaCommand.imagePrompt("Dibuja un gato") != nil,"Spanish")
        check(ChatMediaCommand.imagePrompt("Как сгенерировать изображение?") == nil,"how-to")
        check(!ChatMediaCommand.shouldClassify("Не нужно рисовать картинку",previous:nil),"negative")
        check(ChatMediaCommand.imagePrompt("Найди изображение кота") == nil,"retrieval")
        check(ChatMediaCommand.contextualVariation("А теперь изобрази его ночью", previous:"кот на Марсе")?.contains("кот на Марсе") == true,"context variation")
        check(ChatMediaCommand.contextualVariation("А теперь расскажи о нем", previous:"кот") == nil,"not a variation")
        check(ChatMediaCommand.classifiedPrompt(#"{"action":"generate_image","prompt":"кот"}"#) == "кот","classifier response")
        check(ChatMediaCommand.classifiedPrompt(#"{"action":"text","prompt":"кот"}"#) == nil,"classifier rejects non-image")
        check(ChatMediaCommand.classifiedPrompt("generate_image") == nil,"classifier rejects malformed")
        check(MarkdownTextPolicy.normalizeInlineMarkup("показывается**One UI**сегодня") == "показывается **One UI** сегодня","emphasis boundaries")
        check(MarkdownTextPolicy.normalizeInlineMarkup("вышла21декабря2026") == "вышла 21 декабря 2026","date spacing")
        check(CitationMarkup.indices("Факт [1, 2] [3]. `a[4]`") == Set([1,2,3]),"citation indices")
        check(CitationMarkup.link("Факт [1][2, 3]", sources:[(1,"https://a.com"),(2,"https://b.com"),(3,"https://c.com")]) == "Факт [1](https://a.com) [2](https://b.com) [3](https://c.com)","separate links")
        check(TavilyService.evidenceExcerpt(query:"latest iOS version",snippet:"Apple security releases",raw:"Other information\niOS version 27.3.1\nDecember 21, 2026") .contains("27.3.1"),"full-page release evidence")
        check(!MediaGenerationPolicy.videoEnabled,"video remains disabled")
        let body = Data(String(repeating: "тест", count: 1500).utf8)
        var probe = URLRequest(url: URL(string:"https://example.invalid/")!)
        probe.httpMethod = "POST"
        probe.httpBody = body
        check(MockSearch.payload(probe) == body, "direct POST body")
        probe.httpBodyStream = InputStream(data: body)
        check(probe.httpBody == nil && MockSearch.payload(probe) == body, "streamed POST body")
        MockSearch.responses = [Data(#"{"results":[{"title":"Samsung TV verification","url":"https://samsung.com/tv","content":"Samsung TV warranty","score":0.9}]}"#.utf8),Data(#"{"results":[{"title":"Galaxy S26 Android version update","url":"https://samsung.com/en-us/support/s26","content":"Samsung Galaxy S26 Android software update version","score":0.9},{"title":"Galaxy S26 Android version update","url":"https://samsung.com/ru-ru/support/s26","content":"Samsung Galaxy S26 Android software update version","score":0.9}]}"#.utf8)]
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [MockSearch.self]
        let session = URLSession(configuration:config)
        let result = try await TavilyService(session:session).search(query:resolved,apiKey:"fixture",depth:.basic)
        check(MockSearch.requests.count == 2,"bounded retry on irrelevant official result")
        check(result.sources.count == 1 && result.sources.first?.url.contains("s26") == true,"retry and locale dedup")
        check(MockSearch.requests.allSatisfy{ ($0["include_domains"] as? [String]) == ["samsung.com"] },"strict official preserved")
        session.invalidateAndCancel()
        print("Update 3.9: \(n) checks passed (including mocked Tavily retry)")
    }
}
