import Foundation

/// Treat the model output as data: only accept a bounded JSON array of strings.
enum SearchPlanningPolicy {
    static func queries(from raw: String, limit: Int) -> [String] {
        guard limit > 0, raw.utf8.count <= 16000, let a = raw.firstIndex(of: "["), let b = raw.lastIndex(of: "]"), a <= b,
              let decoded = try? JSONDecoder().decode([String].self, from: Data(raw[a...b].utf8)) else { return [] }
        var seen = Set<String>()
        return Array(decoded.compactMap { q -> String? in
            let clean = q.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count >= 4, clean.count <= 340, seen.insert(clean.lowercased()).inserted else { return nil }
            return clean
        }.prefix(limit))
    }
}
