import Foundation

enum CitationMarkup {
    // Numbers in math, arrays and intervals belong to the answer, even when
    // the same numbers are present in the search results.
    private static let numberGroup = try! NSRegularExpression(pattern: #"(?<![!\\])\[(\d{1,2}(?:\s*[,;]\s*\d{1,2})*)\](?!\()"#)
    private static func citation(_ match: NSTextCheckingResult, in text: String) -> Bool {
        guard let range = Range(match.range, in: text) else { return false }
        let left = text[..<range.lowerBound]
        let right = text[range.upperBound...]
        let sample = String(left.suffix(100))
        if left.filter({ $0 == "$" }).count % 2 == 1 { return false }
        if sample.range(of: #"(?i)(?:[=∈∉⊆∩∪+\-*/:]|\b(?:в|на|от|до|интервал\w*|отрез\w*|диапазон\w*|массив\w*|вектор\w*|координат\w*|range|interval|in|from|array|vector))\s*$"#, options: .regularExpression) != nil { return false }
        if sample.range(of: #"\\\([^)]*$"#,options:.regularExpression) != nil || right.first == "$" { return false }
        return true
    }
    static func historicalText(_ text: String) -> String {
        text.components(separatedBy: "\u{60}").enumerated().map { index, segment in
            guard index.isMultiple(of: 2) else { return segment }
            var value = segment
            for hit in numberGroup.matches(in: segment, range: NSRange(segment.startIndex..., in: segment)).reversed()
                where citation(hit, in: segment) {
                if let range = Range(hit.range, in: value) { value.removeSubrange(range) }
            }
            return value
        }.joined(separator: "\u{60}")
    }
    static func indices(_ text: String) -> Set<Int> {
        let regex = try! NSRegularExpression(pattern: #"(?<![!\\])\[(\d{1,2}(?:\s*[,;]\s*\d{1,2})*)\](?!\()"#)
        var result = Set<Int>()
        for (i, segment) in text.components(separatedBy: "`").enumerated() where i.isMultiple(of: 2) {
            for m in regex.matches(in: segment, range: NSRange(segment.startIndex..., in: segment)) {
                guard citation(m, in: segment), let range = Range(m.range(at: 1), in: segment) else { continue }
                for number in segment[range].split(whereSeparator: { $0 == "," || $0 == ";" }) {
                    if let id = Int(number.trimmingCharacters(in: .whitespaces)), id > 0 { result.insert(id) }
                }
            }
        }
        return result
    }
    static func link(_ text: String, sources: [(Int, String)]) -> String {
        var urls: [Int: String] = [:]
        for (index, raw) in sources where index > 0 {
            guard let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { continue }
            urls[index] = url.absoluteString.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
        }
        guard !urls.isEmpty else { return text }
        let regex = try! NSRegularExpression(pattern: #"(?<![!\\])\[(\d{1,2}(?:\s*[,;]\s*\d{1,2})*)\](?!\()"#)
        var result = "", insideCode = false
        for (index, segment) in text.components(separatedBy: "`").enumerated() {
            if index != 0 { result += "`"; insideCode.toggle() }
            if insideCode { result += segment; continue }
            var part = segment
            for match in regex.matches(in: segment, range: NSRange(segment.startIndex..., in: segment)).reversed() {
                guard citation(match, in: segment), let whole = Range(match.range, in: part), let n = Range(match.range(at: 1), in: part) else { continue }
                let links = part[n].split(whereSeparator: { $0 == "," || $0 == ";" }).map { item -> String in
                    let clean = item.trimmingCharacters(in: .whitespaces)
                    guard let id = Int(clean), let url = urls[id] else { return "[" + clean + "]" }
                    return "[\(id)](\(url))"
                }
                part.replaceSubrange(whole, with: links.joined(separator: " "))
            }
            part = part.replacingOccurrences(of: #"(?<=\))(?=\[\d{1,2}\]\(https?://)"#, with: " ", options: .regularExpression)
            result += part
        }
        return result
    }
}
