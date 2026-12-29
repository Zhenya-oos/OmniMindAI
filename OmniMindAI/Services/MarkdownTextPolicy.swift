import Foundation

/// Small, conservative cleanup for inline Markdown before Foundation's
/// AttributedString parser. Code spans are kept byte-for-byte unchanged.
enum MarkdownTextPolicy {
    static func normalizeInlineMarkup(_ input: String) -> String {
        let segments = input.components(separatedBy: "`")
        return segments.enumerated().map { index, segment in
            index.isMultiple(of: 2) ? normalizeProse(segment) : segment
        }.joined(separator: "`")
    }

    static func protectBoundarySpaces(_ input: String) -> String {
        input.components(separatedBy: "`").enumerated().map { index, segment in
            guard index.isMultiple(of: 2) else { return segment }
            var value = replacing(#"(?<=\S) (?=(?:\*\*|__|\[\d{1,2}\]\(https?://))"#, in: segment, with: "\u{00a0}")
            value = replacing(#"(?<=\*\*|__|\)) (?=[\p{L}\p{N}])"#, in: value, with: "\u{00a0}")
            return value
        }.joined(separator: "`")
    }

    static func restoreParsedSpaces(_ parsed: AttributedString, source: String) -> AttributedString {
        // Repair a missing separator only at a rendered attribute boundary
        // that is explicitly separated in the normalized source.
        let regex = try! NSRegularExpression(pattern: #"(?<!\*)(\*\*|__)([^\n]+?)\1(?!\*)"#)
        var pairs: [(String, String)] = []
        for (i, segment) in source.components(separatedBy: "`").enumerated() where i.isMultiple(of: 2) {
            for match in regex.matches(in: segment, range: NSRange(segment.startIndex..., in: segment)) {
                guard let whole = Range(match.range, in: segment), let body = Range(match.range(at: 2), in: segment) else { continue }
                let inner = String(segment[body]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !inner.isEmpty, !inner.contains("["), !inner.contains("\\") else { continue }
                let before = segment[..<whole.lowerBound].suffix(96), after = segment[whole.upperBound...].prefix(96)
                if before.last?.isWhitespace == true {
                    let left = before.reversed().drop(while: { $0.isWhitespace }).prefix(while: { !$0.isWhitespace }).reversed()
                    let l = String(left.suffix(24)), r = String(inner.prefix(while: { !$0.isWhitespace }).prefix(24))
                    if !l.isEmpty, !r.isEmpty { pairs.append((l,r)) }
                }
                if after.first?.isWhitespace == true {
                    let l = String(inner.reversed().prefix(while: { !$0.isWhitespace }).reversed().suffix(24))
                    let r = String(after.drop(while: { $0.isWhitespace }).prefix(while: { !$0.isWhitespace }).prefix(24))
                    if !l.isEmpty, !r.isEmpty { pairs.append((l,r)) }
                }
            }
        }
        guard !pairs.isEmpty else { return parsed }
        let chars = parsed.characters
        var offsets: [Int] = []
        for run in parsed.runs.dropFirst() {
            let index = run.range.lowerBound
            guard index > chars.startIndex, index < chars.endIndex,
                  !chars[chars.index(before: index)].isWhitespace, !chars[index].isWhitespace else { continue }
            let left = String(chars[..<index].suffix(24)), right = String(chars[index...].prefix(24))
            if pairs.contains(where: { left.hasSuffix($0.0) && right.hasPrefix($0.1) }) {
                offsets.append(chars.distance(from: chars.startIndex, to: index))
            }
        }
        var fixed = parsed
        for offset in offsets.reversed() {
            let index = fixed.characters.index(fixed.startIndex, offsetBy: offset)
            fixed.replaceSubrange(index..<index, with: AttributedString(" "))
        }
        return fixed
    }

    static func prepareMessage(_ input: String) -> String {
        // Keep code fences and their contents intact. Trim emphasis around math as a unit,
        // because the renderer splits formulas from surrounding Markdown.
        let blocks = input.components(separatedBy: "```")
        return blocks.enumerated().map { index, block in
            guard index.isMultiple(of: 2) else { return block }
            let spans = block.components(separatedBy: "`")
            return spans.enumerated().map { spanIndex, span in
                guard spanIndex.isMultiple(of: 2) else { return span }
                var value = span
                if let regex = try? NSRegularExpression(pattern: #"(\*\*|__)([^\n]+?)\1"#) {
                    for match in regex.matches(in: span, range: NSRange(span.startIndex..., in: span)).reversed() {
                        guard let whole = Range(match.range, in: value), let content = Range(match.range(at: 2), in: value) else { continue }
                        let inner = String(value[content])
                        if inner.range(of: #"\$[^\n$]+\$|\\\([^\n]*?\\\)|\\\[[^\n]*?\\\]"#, options: .regularExpression) != nil {
                            value.replaceSubrange(whole, with: inner)
                        }
                    }
                }
                value = replacing(#"(?m)^([ \t]*)(?:[*]|[-+](?![ \t]+(?:\d|[a-zA-Z]\s*[=+\-*/])))[ \t]+"#, in: value, with: "$1• ")
                value = replacing(#"(?m)^([ \t]*)>+[ \t]*"#, in: value, with: "$1│ ")
                return value
            }.joined(separator: "`")
        }.joined(separator: "```")
    }
    private static func normalizeProse(_ input: String) -> String {
        var value = input

        // Preserve link destinations while repairing visible dates.
        value = normalizeVisibleDates(value)
        value = replacing(#"(?<=[\p{L}\p{N}.,!?])(?=\[\d{1,2}\]\(https?://)"#, in: value, with: " ")

        // Restore whitespace around complete emphasis runs before Markdown parsing.
        // Never modify URL targets or code spans.
        let emphasis = try! NSRegularExpression(pattern: #"(?<!\*)(\*\*)([^*\n]+?)\1(?!\*)"#)
        for match in emphasis.matches(in: value, range: NSRange(value.startIndex..., in: value)).reversed() {
            guard let whole = Range(match.range, in: value), let inner = Range(match.range(at: 2), in: value) else { continue }
            let body = value[inner].trimmingCharacters(in: .whitespaces)
            guard !body.isEmpty, !body.contains("https://"), !body.contains("http://") else { continue }
            let before = whole.lowerBound > value.startIndex ? value[value.index(before: whole.lowerBound)] : nil
            let after = whole.upperBound < value.endIndex ? value[whole.upperBound] : nil
            let left = before.map { $0.isLetter || $0.isNumber || [":", "—", "–", ",", ";"].contains($0) } ?? false
            let right = after.map { $0.isLetter || $0.isNumber } ?? false
            value.replaceSubrange(whole, with: (left ? " " : "") + "**" + body + "**" + (right ? " " : ""))
        }
        // A second pass over ** can mistake a closing delimiter before a
        // period for an opening delimiter and eat the next word boundary.
        value = replacing(
            #"(?<![\p{L}\p{N}*])\*(?![\s*])([^*\n]*?[^*\s])[ \t]+\*(?!\*)"#,
            in: value,
            with: "*$1*"
        )
        value = replacing(
            #"(?<![\p{L}\p{N}_])_(?![\s_])([^_\n]*?[^_\s])[ \t]+_(?!_)"#,
            in: value,
            with: "_$1_"
        )

        value = replacing(#"(?<![\p{L}\p{N}_])__(?![\s_])([^_\n]*?[^_\s])[ \t]+__(?!_)"#, in: value, with: "__$1__")
        // A horizontal-rule marker is noisy in the compact chat layout. Keep
        // the section break as a normal line break instead of a visible '---'.
        value = replacing(
            #"(?m)^[ \t]*(?:-{3,}|\*{3,}|_{3,})[ \t]*(?:\n|$)"#,
            in: value,
            with: ""
        )

        // Keep paragraph/list separation readable without large blank gaps.
        value = replacing(#"(?:\n[ \t]*){2,}"#, in: value, with: "\n")
        return value
    }

    private static func normalizeVisibleDates(_ input: String) -> String {
        func repair(_ text: String) -> String {
            var value = text
            value = replacing(#"(?i)([\p{L}])(?=\d{1,2}\s*(?:января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря))"#, in: value, with: "$1 ")
            value = replacing(#"(?i)(?<=\d)(?=(?:января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря|Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\b|(?:января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря|Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\d)"#, in: value, with: " ")
            value = replacing(#"(?i)(января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря|Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)(?=\d{4}\b)"#, in: value, with: "$1 ")
            return value
        }
        let urls = try! NSRegularExpression(pattern: #"https?://[^\s)<>\]]+"#)
        var cursor = input.startIndex, result = ""
        for match in urls.matches(in: input, range: NSRange(input.startIndex..., in: input)) {
            guard let range = Range(match.range, in: input) else { continue }
            result += repair(String(input[cursor..<range.lowerBound])) + String(input[range])
            cursor = range.upperBound
        }
        return result + repair(String(input[cursor...]))
    }

    private static func replacing(_ pattern: String, in source: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return source }
        let range = NSRange(source.startIndex..<source.endIndex, in: source)
        return regex.stringByReplacingMatches(in: source, range: range, withTemplate: template)
    }
}
