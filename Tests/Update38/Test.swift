import Foundation

@main struct Test {
    static func main() {
        var n = 0
        func check(_ result: @autoclosure () -> Bool, _ label: String) {
            precondition(result(), label); n += 1
        }
        for id in ["gemini-4-flash", "gemini-2.5-pro", "gemma-3-27b-it", "cx/gpt-6.2-sol", "cc/claude-haiku-5-5", "am/nemotron-3-nano-omni-30b-a3b-reasoning", "openrouter/free", "am/free", "particle-ai/particle-1:free", "prime-intellect/intellect-4:free"] {
            check(ModelCatalogPolicy.isChat(id), id)
        }
        for id in ["gemini-transcribe-1", "gemini-2.5-flash-image", "gemini-2.5-flash-native-audio-preview", "gemini-robotics-er-1.5-preview", "gemini-live-2.5-flash", "veo-2.0-generate-001", "imagen-3.0-generate-002", "gemini-embedding-001", "am/riva-translate-4b-instruct-v2", "anymedia/kling-3.0", "xai/grok-imagine-video-1.5", "cx/gpt-image-2.5", "anymedia/fibo-2", "am/flux.2-klein-4b", "openai/whisper:free"] {
            check(!ModelCatalogPolicy.isChat(id), id)
        }
        check(ModelCatalogPolicy.googleChat("gemini-4-flash", methods: ["generateContent"]), "Google chat")
        check(!ModelCatalogPolicy.googleChat("gemini-4-flash", methods: ["predict"]), "Google methods")
        check(!ModelCatalogPolicy.googleChat("gemini-transcribe-1", methods: ["generateContent"]), "Google specialized")
        check(ModelCatalogPolicy.isImage("cx/gpt-image-2.5"), "image")
        check(!ModelCatalogPolicy.isImage("veo-2.0-generate-001"), "video not image")
        check(!ModelCatalogPolicy.isImage("gemini-4-flash"), "chat not image")
        var row: [String: Any] = ["id": "prime-intellect/intellect-4:free", "architecture": ["input_modalities": ["text", "image"], "output_modalities": ["text"]], "pricing": ["prompt": "0", "completion": "0"]]
        check(ModelCatalogPolicy.routerChat(row), "multimodal input allowed")
        row["pricing"] = ["prompt": "0", "completion": "0.01"]
        check(!ModelCatalogPolicy.routerChat(row), "paid disguised as free")
        row["pricing"] = ["prompt": "0", "completion": "0"]
        row["architecture"] = ["input_modalities": ["text"], "output_modalities": ["image"]]
        check(!ModelCatalogPolicy.routerChat(row), "image output only")
        row.removeValue(forKey: "architecture")
        check(!ModelCatalogPolicy.routerChat(row), "unknown capability")
        check(ChatMediaCommand.imagePrompt("Можешь сгенерировать изображение: кот на Марсе?") == "кот на Марсе?", "polite request")
        check(ChatMediaCommand.imagePrompt("Сделай картинку кота") == "кота", "direct request")
        check(ChatMediaCommand.imagePrompt("/image кот") == "кот", "slash remains")
        check(ChatMediaCommand.imagePrompt("Нарисуй как сделать это") == nil, "instructions not image")
        check(ChatMediaCommand.imagePrompt("Создай документ со словом изображение") == nil, "document not image")
        check(ChatMediaCommand.imagePrompt("Как сгенерировать изображение?") == nil, "how-to not image")
        check(ChatMediaCommand.imagePrompt("Сгенерируй видео про Марс") == nil, "video not image")
        check(ChatMediaCommand.imagePrompt("Запусти ты", pending: "кот") == "кот", "followup")
        check(ChatMediaCommand.imagePrompt("Ну ты это сделай", pending: "кот") == "кот", "followup 2")
        check(ChatMediaCommand.imagePrompt("Запусти ты") == nil, "no context no billing")
        let earlier: [(Bool,String,Bool)] = [(true,"Нарисуй кота",false),(false,"Можно в студии",false)]
        check(ChatMediaCommand.pendingPrompt(earlier) == "кота", "pending request")
        check(ChatMediaCommand.pendingPrompt(earlier + [(true,"Запусти ты",false)]) == "кота", "pending chain")
        check(ChatMediaCommand.pendingPrompt(earlier + [(true,"Что такое DESI?",false)]) == nil, "topic changed")
        check(ChatMediaCommand.pendingPrompt(earlier + [(false,"Изображение создано.",true)]) == nil, "already generated")
        check(ChatMediaCommand.pendingPrompt(earlier + [(false,"⚠️ Ошибка сети",false)]) == nil, "ambiguous paid status no retry")
        check(ModelCatalogPolicy.contextText("⚠️ Достигнут лимит") == nil, "no errors in model history")
        check(ModelCatalogPolicy.contextText("Текст\n\n⚠️ Генерация остановлена.") == "Текст", "keep partial answer")
        check(MarkdownTextPolicy.normalizeInlineMarkup("21декабря2026") == "21 декабря 2026", "Russian date")
        check(MarkdownTextPolicy.normalizeInlineMarkup("21Dec2026") == "21 Dec 2026", "English date")
        check(MarkdownTextPolicy.normalizeInlineMarkup("`21Dec2026`") == "`21Dec2026`", "code unchanged")
        check(MarkdownTextPolicy.normalizeInlineMarkup("Факт[1](https://example.com)") == "Факт [1](https://example.com)", "citation gap")
        check(MarkdownTextPolicy.normalizeInlineMarkup("[Дата](https://example.com/21Dec2026)") == "[Дата](https://example.com/21Dec2026)", "link destination preserved")
        check(!AnyModelCatalog.text.contains("am/riva-translate-4b-instruct-v2"), "specialized AnyModel route removed")
        typealias Policy = MediaGenerationPolicy
        let photo = Policy.chatImageSettings("Нарисуй космос 16:9 в высоком качестве", previous: "9:16", model: Policy.gptImage, ratio: "1:1", quality: "auto")
        check(photo.ratio == "16:9" && photo.quality == "high", "chat overrides studio")
        func clip(_ prompt: String) -> [String: Any]? {
            Policy.videoRequestBody(model: Policy.kling, prompt: prompt, ratio: "16:9", duration: 5, resolution: "720p", audio: true)
        }
        let video = clip("Видео 9:16 на 10 секунд, 1080p без звука")
        check(video?["aspect_ratio"] as? String == "9:16", "vertical clip")
        check(video?["duration"] as? Int == 10, "duration")
        check(video?["resolution"] as? String == "1080p", "resolution")
        check(video?["generate_audio"] as? Bool == false, "silent clip")
        check(clip("4K без звука")?["generate_audio"] as? Bool == false, "4K silent")
        check(clip("21:9 на 7 секунд")?["aspect_ratio"] as? String == "21:9", "custom ratio")
        check(clip("8K на 7 секунд")?["resolution"] as? String == "8k", "custom resolution")
        for model in Policy.videos {
            for ratio in Policy.ratios(model: model, video: true) {
                for resolution in Policy.resolutions(model) {
                    let body = Policy.videoBody(model: model, prompt: "test", ratio: ratio, duration: 7, resolution: resolution, audio: false)
                    check(body["resolution"] as? String == resolution.lowercased(), "resolution preserved")
                    check(body["aspect_ratio"] as? String == ratio, "ratio preserved")
                    check(body["duration"] as? Int == 7, "duration preserved")
                    check(body["generate_audio"] as? Bool == false, "audio preserved")
                }
            }
        }
        check(clip("Звёзды")?["duration"] as? Int == 5, "default duration")
        check(!MediaGenerationPolicy.videoEnabled, "video off")
        check(AssistantContext.instruction(model: "test", mode: "cloud").contains("Генерация видео отключена"), "tool manifest")
        print("Update 3.8: \(n) policy checks passed")
    }
}
