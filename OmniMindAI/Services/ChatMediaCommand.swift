import Foundation

enum ChatMediaCommand {
    static func imagePrompt(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.lowercased().hasPrefix("/image ") else { return nil }
        let prompt = String(t.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
        return prompt.isEmpty ? nil : prompt
    }
}
