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
                value = replacing(#"(?m)^([ \t]*)[-*+] +"#, in: value, with: "$1• ")
                value = replacing(#"(?m)^([ \t]*)>+[ \t]*"#, in: value, with: "$1│ ")
                return value
            }.joined(separator: "`")
        }.joined(separator: "```")
    }
    private static func normalizeProse(_ input: String) -> String {
        var value = input

        // Models sometimes emit a space immediately before a closing emphasis
        // marker (for example, **2.6σ **), which Foundation leaves unformatted.
        value = replacing(
            #"(\*\*|__)([^\n]*?\S)[ \t]+\1"#,
            in: value,
            with: "$1$2$1"
        )
        value = replacing(
            #"(?<!\*)\*([^*\n]*?\S)[ \t]+\*(?!\*)"#,
            in: value,
            with: "*$1*"
        )
        value = replacing(
            #"(?<!_)_([^_\n]*?\S)[ \t]+_(?!_)"#,
            in: value,
            with: "_$1_"
        )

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

    private static func replacing(_ pattern: String, in source: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return source }
        let range = NSRange(source.startIndex..<source.endIndex, in: source)
        return regex.stringByReplacingMatches(in: source, range: range, withTemplate: template)
    }
}
