import Foundation

@main struct Update33Tests {
    static func main() {
        let original = "А поищи ты в сети. Мне прямо интересно стало. Может найдешь такое приложение, в котором все это работает из коробки"
        let retry = "Попробуй еще раз"
        let more = "Я включил поиск. Иди в сеть. Поищи"
        let prior = "OmniMind AI для iOS, локальные модели, память, графики, DOCX"
        let resolved = SearchQueryPolicy.contextual(original,previous:[],featureContext:prior)
        precondition(resolved.contains("charts") && resolved.contains("ios") && SearchIntentPolicy.needsSearch(resolved))
        precondition(SearchQueryPolicy.contextual(retry,previous:[original],featureContext:prior)==resolved)
        precondition(SearchQueryPolicy.contextual(more,previous:[original,retry],featureContext:prior)==resolved)
        precondition(SearchQueryPolicy.contextual(more,previous:["Спасибо"]).isEmpty)
        precondition(SearchQueryPolicy.retry(retry) && SearchQueryPolicy.retry(more))
        precondition(SearchQueryPolicy.officialDomain(resolved)==nil)
        precondition(SearchQueryPolicy.relevance(query:resolved,title:"SOS или Нет сети на iOS",url:"https://support.apple.com",snippet:"Перезагрузка iOS")==0)
        precondition(SearchQueryPolicy.relevance(query:resolved,title:"AI chat apps for iOS",url:"https://example.org",snippet:"local models and memory")>0)
        let query = "Сравни iPhone 16 pm и 17 pm"
        precondition(SearchQueryPolicy.phoneModels(query) == ["iPhone 16 Pro Max", "iPhone 17 Pro Max"])
        precondition(SearchQueryPolicy.officialDomain(query) == "apple.com")
        precondition(SearchQueryPolicy.isOfficial("https://support.apple.com/specs", domain: "apple.com"))
        precondition(!SearchQueryPolicy.isOfficial("https://apple.com.example.org/specs", domain: "apple.com"))
        precondition(SearchQueryPolicy.relevance(query: query, title: "ChatGPT chats", url: "https://example.com", snippet: "2026 Telegram folders") == 0)
        precondition(SearchQueryPolicy.relevance(query: query, title: "iPhone 17 Pro Max", url: "https://apple.com/iphone", snippet: "technical specifications") > 0)
        precondition(MathMarkup.split("Формула $E=mc^2$.") == [.text("Формула "), .formula("E=mc^2", display: false), .text(".")])
        precondition(MathMarkup.split("\\[\\frac{1}{2}\\]") == [.formula("\\frac{1}{2}", display: true)])
        precondition(MathMarkup.split("$$\\int_0^1 x dx$$") == [.formula("\\int_0^1 x dx", display: true)])
        precondition(MathMarkup.split("`$x$`") == [.text("`$x$`")])
        precondition(MathMarkup.split("$$x+") == [.text("$$x+")])
        precondition(MathMarkup.split("$5 and $10") == [.text("$5 and $10")])
        precondition(MathMarkup.split("\\(a+b\\)") == [.formula("a+b", display: false)])
        let received = "Привет 👋 " + String(repeating: "строка ", count: 40)
        var shown = "Привет 👋 "
        for _ in 0..<20 { shown = StreamPresentationPolicy.next(shown: shown, received: received) }
        precondition(shown == received)
        precondition(StreamPresentationPolicy.next(shown: "old", received: "new") == "new")
        precondition(HTTPRetryPolicy.delay(status: 404, retryAfter: nil) == nil)
        precondition(HTTPRetryPolicy.delay(status: 429, retryAfter: "60") == nil)
        precondition(HTTPRetryPolicy.delay(status: 429, retryAfter: "2") == 2)
        precondition(HTTPRetryPolicy.delay(status: 503, retryAfter: nil) == 1.5)
        precondition(GGUFFilePolicy.isProjector("mmproj-F16.gguf"))
        for name in ["Gemma-3-4B-IT-Q4_K_M.gguf", "Ternary-Bonsai-2-9B-Q2_0.gguf", "Unlisted-VL-7B.gguf"] {
            precondition(GGUFFilePolicy.isTextCandidate(name))
        }
        for name in ["mmproj-Q8_0.gguf","Bonsai-2-9B-mmproj-BF16.gguf","vision-encoder.gguf"] {
            precondition(!GGUFFilePolicy.isTextCandidate(name) && GGUFFilePolicy.isVisionCandidate(name))
        }
        precondition(!GGUFFilePolicy.isVisionCandidate("audio-mmproj.gguf"))
        precondition(!GGUFFilePolicy.isVisionCandidate("something.gguf"))
        precondition(!GGUFFilePolicy.isTextCandidate("Ternary-Bonsai-2-9B-PQ2_0.gguf"))
        precondition(!GGUFFilePolicy.isVisionCandidate("mmproj-00001-of-00002.gguf"))
        let visionRAM = GGUFFilePolicy.visionMemory(model: 2_556_640_128, projector: 625_000_000, physical: 8_000_000_000)
        precondition(visionRAM.required > 4_400_000_000 && visionRAM.required < visionRAM.budget)
        let setup = GoogleLiveProtocol.setup(engine: .gemini4, targetLanguage: "ru")["setup"] as! [String: Any]
        precondition(setup["model"] as? String == "models/gemini-4-live")
        let translate = GoogleLiveProtocol.setup(engine: .translate, targetLanguage: "ru")["setup"] as! [String: Any]
        let gen = translate["generationConfig"] as! [String: Any]
        precondition((gen["translationConfig"] as? [String: Any])?["targetLanguageCode"] as? String == "ru")
        let event = GoogleLiveProtocol.parse(["setupComplete": [:], "serverContent": ["turnComplete": true, "inputTranscription": ["text": "hi"], "outputTranscription": ["text": "hello"], "modelTurn": ["parts": [["inlineData": ["mimeType": "audio/pcm;rate=24000", "data": "AAE="]]]]]])
        precondition(event.ready && event.turnComplete && event.input == "hi" && event.output == "hello" && event.audio == [Data([0,1])])
        print("Update 3.3: policy checks passed")
    }
}
