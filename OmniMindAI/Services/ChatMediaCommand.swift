import Foundation

enum ChatMediaCommand {
    static func imagePrompt(_ text: String, pending: String? = nil) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix("/image ") {
            let prompt = String(t.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
            return prompt.isEmpty ? nil : prompt
        }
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
            if visual, !vague, !prompt.isEmpty, !lower.hasPrefix("как ") { return prompt }
        }
        guard let pending, !pending.isEmpty else { return nil }
        let followUp = #"(?i)^(?:(?:ну|да|а)\s*[,!.]?\s*)?(?:пожалуйста[, ]+)?(?:запусти(?:\s+(?:ты|генерацию|её|ее|его))?|(?:ты\s+)?(?:это\s+)?сделай(?:\s+(?:это|ты|сам|самостоятельно))?|давай(?:\s+(?:уже|генерируй|сгенерируй|нарисуй))?|(?:сгенерируй|создай|нарисуй)(?:\s+(?:изображение|картинку|фото|это|её|ее|его))?)\s*[.!?]*$"#
        return t.range(of: followUp, options: .regularExpression) != nil ? pending : nil
    }

    /// Only the latest uninterrupted image request is eligible for a follow-up.
    /// A successful attachment, unrelated user request, or video request clears it.
    static func pendingPrompt(_ turns: [(isUser: Bool, text: String, hasImage: Bool)]) -> String? {
        var pending: String?
        for turn in turns.suffix(12) {
            if turn.hasImage || (!turn.isUser && turn.text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("⚠️")) { pending = nil; continue }
            guard turn.isUser else { continue }
            pending = imagePrompt(turn.text, pending: pending)
        }
        return pending
    }
}
