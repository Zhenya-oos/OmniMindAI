import Foundation

enum ChatMediaCommand {
    static func imagePrompt(_ text: String, pending: String? = nil) -> String? {
        let t = normalizedRequest(text)
        if t.lowercased().hasPrefix("/image ") {
            let prompt = String(t.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
            return prompt.isEmpty ? nil : prompt
        }
        guard !isExplanation(t) else { return nil }
        // Explicit creative intent; questions about how generation works never bill.
        let pattern = #"(?i)^(?:(?:ну|а)\s+)?(?:пожалуйста[, ]+)?(?:(?:можешь|можете|мог бы|сможешь)\s+)?(?:нарисуй|нарисовать|изобрази|сгенерируй|сгенерировать|создай|создать|сделай|сделать|generate|draw|create)\s+(?:(?:мне|нам|an?|me)\s+)?(?:(?:изображение|картинку|фото|иллюстрацию|арт|image|picture|illustration|photo)\s*(?:[:—-]\s*|\s+))?(.+)$"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: .dotMatchesLineSeparators),
           let match = regex.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
           let range = Range(match.range(at: 1), in: t) {
            let prompt = String(t[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            // Generic verbs require an explicit image noun. Only draw/depict imply images alone.
            let lower = t.lowercased()
            let visual = lower.range(of: #"^(?:(?:ну|а)\s+)?(?:пожалуйста[, ]+)?(?:(?:можешь|можете|мог бы|сможешь)\s+)?(?:(?:нарисуй|нарисовать|изобрази|draw)\b|(?:сгенерируй|сгенерировать|создай|создать|сделай|сделать|generate|create)\s+(?:(?:мне|нам|an?|me)\s+)?(?:изображение|картинку|фото|иллюстрацию|арт|image|picture|illustration|photo)\b)"#, options: .regularExpression) != nil
            let vague = prompt.lowercased().range(of: #"^(?:как\b|how to\b|это[.!?]*$|его[.!?]*$|её[.!?]*$|ее[.!?]*$|изображение[.!?]*$|картинку[.!?]*$|фото[.!?]*$|иллюстрацию[.!?]*$|арт[.!?]*$|image[.!?]*$)"#, options: .regularExpression) != nil
            if visual, !vague, !prompt.isEmpty, !lower.hasPrefix("как "), !prompt.lowercased().hasPrefix("как "), !prompt.lowercased().hasPrefix("how ") { return prompt }
        }
        if let more = extendedPrompt(t), !more.isEmpty { return more }
        guard let pending, !pending.isEmpty else { return nil }
        let followUp = #"(?i)^(?:(?:ну|да|а|так)\s*[,!.]?\s*)?(?:пожалуйста[, ]+)?(?:запусти(?:\s+(?:ты|генерацию|её|ее|его))?|попробуй\s+(?:ещ[её]\s+раз|снова)|повтори(?:\s+генерацию)?|(?:ты\s+)?(?:это\s+)?сделай(?:\s+(?:это|ты|сам|самостоятельно))?|давай(?:\s+(?:уже|генерируй|сгенерируй|нарисуй))?|(?:сгенерируй|создай|нарисуй)(?:\s+(?:изображение|картинку|фото|это|её|ее|его))?)\s*[.!?]*$"#
        return t.range(of: followUp, options: .regularExpression) != nil ? pending : nil
    }

    private static func normalizedRequest(_ text: String) -> String {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.replacingOccurrences(of: #"(?i)^(?:(?:омни|omni|такт|друг|брат)[,!:]\s*|(?:а\s+)?(?:ну\s+)?(?:давай|пожалуйста|please)[, ]+)"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?i)^(?:а\s+)?(?:can|could|would)\s+you\s+(?:please\s+)?"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?i)^(?:а\s+)?(?:ты\s+)?не\s+мо(?:г|гла)\s+бы\s+(?:ты\s+)?"#, with: "", options: .regularExpression)
        return t
    }
    private static func isExplanation(_ t: String) -> Bool {
        t.range(of: #"(?i)^(?:как\b|почему\b|что\b|объясни\b|расскажи\b|научи\b|how\b|why\b|what\b|explain\b|describe how\b|не\s|don't\s|do not\s)|(?:промпт|prompt)\s+(?:для|for)\s+(?:генерац|image)|(?:найди|поищи|search for|find)\s+(?:картин|изображ|фото|image|picture)"#, options: .regularExpression) != nil
    }
    private static func extendedPrompt(_ t: String) -> String? {
        // More common grammatical forms and explicit requests, including other languages.
        let patterns = [
            #"(?i)^(?:создай|сделай|сгенерируй|нарисуй|построй)\s+((?:[\p{L}-]+\s+){0,6}(?:визуализацию|панораму|иллюстрацию|фотореалистичный рендер|рендер|арт|постер|обои)\b.+)$"#,
            #"(?i)^(?:а\s+)?(?:я\s+)?(?:хочу|хотел бы|хотела бы|мне нужно|мне нужна|мне нужен|i want|i would like)\s+(?:увидеть\s+|получить\s+|создать\s+|to see\s+|to generate\s+|to create\s+)?(?:изображение|картинку|картинка|фото|иллюстрацию|арт|an image|a picture|an illustration|a photo)\s*[:—-]?\s+(.+)$"#,
            #"(?i)^(?:покажи|визуализируй|создашь|нарисуешь|сгенерируешь|сделаешь|render|illustrate|depict|paint|dibuja|genera una imagen de|dessine|dessinez|zeichne|erzeuge ein bild von|нарисуй-ка)\s+(?:мне\s+|нам\s+|an?\s+)?(.+)$"#,
            #"(?i)^(?:можно|можешь|сможешь|не мог бы ты|не могла бы ты)\s+(?:мне\s+)?(?:нарисовать|изобразить|сгенерировать изображение|создать картинку|сделать изображение)\s*[:—-]?\s+(.+)$"#
        ]
        // 'Show' can mean retrieval; require explicit image generation or illustration.
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .dotMatchesLineSeparators),
                  let m = regex.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let range = Range(m.range(at: 1), in: t) else { continue }
            let prompt = String(t[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if t.lowercased().hasPrefix("покажи") { continue }
            if prompt.range(of: #"(?i)^(?:как|how|это|его|её|ее|картинку|изображение|фото|image|picture|video|видео|документ)[.!?]*$"#, options: .regularExpression) == nil,
               !prompt.lowercased().hasPrefix("как "), !prompt.lowercased().hasPrefix("how "), !prompt.isEmpty { return prompt }
        }
        return nil
    }
    private static func isNonVisualFollowUp(_ t: String) -> Bool {
        t.range(of: #"(?i)\b(?:посчитай|вычисли|рассчитай|объясни|расскажи|опиши|сравни|доказательств\w*|пример\w*|ссылк\w*|источник\w*|ответ\w*|формул\w*|уравнени\w*|массу|calculate|compute|describe|example|link|source|answer)\b"#, options: .regularExpression) != nil
    }
    static func contextualVariation(_ text: String, previous: String?) -> String? {
        guard let previous, !previous.isEmpty, !isExplanation(text) else { return nil }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isNonVisualFollowUp(t) else { return nil }
        let pattern = #"(?i)^(?:а\s+)?(?:теперь|тогда|now)\s+(?:(?:нарисуй|изобрази|сгенерируй|сделай|покажи|draw|depict|render|show)\s+)?(?:его|её|ее|их|того же|то же|такой же|такую же|him|her|it|the same)\s+(.+)$"#
        let edit = #"(?i)^(?:а\s+)?(?:теперь\s+)?(?:(?:добавь|убери|замени|измени|add|remove|replace)\s+.+|(?:сделай|make)\s+.*(?:фон|цвет|ярче|темнее|светлее|реалистич|стил|ракурс|контраст|background|color|brighter|darker|realistic).*)$"#
        let cue = t.range(of: #"(?i)\b(?:нарисуй|изобрази|покажи|сгенерируй|фон|стил\w*|ночью|ракурс\w*|draw|depict|render|show|background|style)\b"#, options: .regularExpression) != nil
        let matches = (cue && t.range(of: pattern, options: .regularExpression) != nil) || t.range(of: edit, options: .regularExpression) != nil
        guard matches, t.range(of: #"(?i)\b(?:код|таблицу|текст|файл|документ|видео|поиск|code|table|text|file|video)\b"#, options: .regularExpression) == nil else { return nil }
        return "Предыдущий сюжет: " + previous + "\nНовый вариант по запросу: " + t
    }
    static func recentSuccessfulPrompt(_ turns: [(isUser: Bool, text: String, hasImage: Bool)]) -> String? {
        guard let last = turns.last, !last.isUser, last.hasImage else { return nil }
        if last.text.hasPrefix("[image-prompt]") { return String(last.text.dropFirst(14)) }
        let before = Array(turns.dropLast())
        return pendingPrompt(before)
    }
    // Semantic classification is allowed only for a plausible request, not routine chats.
    static func shouldClassify(_ text: String, previous: String?) -> Bool {
        let t = normalizedRequest(text)
        guard !isExplanation(t), t.count <= 2000, t.count >= 5, t.range(of: #"(?i)(?:не (?:надо|нужно|хочу|рисуй|генерируй)|do not|don't)"#, options: .regularExpression) == nil else { return false }
        let visual = t.range(of: #"(?i)картин|изображ|рисун|нарис|иллюстрац|визуализ|фотореал|портрет|\bарт\b|\b(?:image|picture|draw|illustrat|paint|render|poster|portrait)\w*\b"#, options: .regularExpression) != nil
        let intent = t.range(of: #"(?i)хочу|сдела|созда|сгенер|изобраз|нарис|мог|мож|давай|нуж|попроб|\b(?:want|make|create|generate|draw|could|please|render)\w*\b"#, options: .regularExpression) != nil
        return !isNonVisualFollowUp(t) && (visual && intent || (previous != nil && t.range(of: #"(?i)^(?:а\s+)?(?:теперь|давай|now)\b"#, options: .regularExpression) != nil))
    }
    static func classifiedPrompt(_ raw: String) -> String? {
        struct Decision: Decodable { let action: String; let prompt: String? }
        guard raw.utf8.count <= 8192, let first = raw.firstIndex(of: "{"), let last = raw.lastIndex(of: "}"), first <= last,
              let result = try? JSONDecoder().decode(Decision.self, from: Data(raw[first...last].utf8)), result.action == "generate_image",
              let prompt = result.prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty, prompt.count <= 3000 else { return nil }
        return prompt
    }

    /// Only the latest uninterrupted image request is eligible for a follow-up.
    /// A successful attachment, unrelated user request, or video request clears it.
    static func pendingPrompt(_ turns: [(isUser: Bool, text: String, hasImage: Bool)]) -> String? {
        var pending: String?
        var previous: String?
        for turn in turns.suffix(12) {
            if turn.hasImage { previous = turn.text.hasPrefix("[image-prompt]") ? String(turn.text.dropFirst(14)) : pending; pending = nil; continue }
            if !turn.isUser {
                if turn.text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("⚠️") { pending = nil; previous = nil }
                continue
            }
            let prompt = contextualVariation(turn.text, previous: pending ?? previous) ?? imagePrompt(turn.text, pending: pending)
            if let prompt { pending = String(prompt.prefix(3000)) }
            else if pending != nil, turn.text.range(of: #"(?i)^(?:нет[,.!]?\s*)?(?:я\s+)?(?:просил[а]?|хотел[а]?|имел[а]? в виду)\s+.*(?:изображение|картинку|фото).*(?:не текст|не описан)"#, options: .regularExpression) != nil { /* Explicit correction preserves the unresolved visual request. */ }
            else { pending = nil; previous = nil }
        }
        return pending
    }
}
