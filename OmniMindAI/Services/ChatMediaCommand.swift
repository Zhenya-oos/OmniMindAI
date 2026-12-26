import Foundation

enum ChatMediaCommand {
    static func imagePrompt(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix("/image ") {
            let prompt = String(t.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
            return prompt.isEmpty ? nil : prompt
        }
        // Conservative direct imperatives only: explanations, questions and quoted examples must not trigger billing.
        let pattern = #"(?i)^(?:пожалуйста[, ]+)?(?:нарисуй|сгенерируй\s+(?:мне\s+)?(?:изображение|картинку|фото|иллюстрацию|арт)|создай\s+(?:мне\s+)?(?:изображение|картинку|фото|иллюстрацию|арт)|generate\s+(?:an?\s+)?(?:image|picture|illustration|photo)|draw|create\s+(?:an?\s+)?(?:image|picture|illustration|photo))\s*[:—-]?\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .dotMatchesLineSeparators),
              let match = regex.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
              let range = Range(match.range(at: 1), in: t) else { return nil }
        let prompt = String(t[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !prompt.hasPrefix("как "), !prompt.hasPrefix("how to ") else { return nil }
        return prompt
    }
}
