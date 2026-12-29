import Foundation

/// Split only complete math delimiters outside inline code. Unfinished streaming
/// tails remain literal and can be re-parsed when their closing delimiter arrives.
enum MathMarkup {
    enum Part: Equatable { case text(String), formula(String, display: Bool) }
    static func split(_ text: String) -> [Part] {
        let chars = Array(text)
        var result: [Part] = [], plain = "", i = 0, codeTicks = 0
        func matches(_ s: String, at p: Int) -> Bool {
            let a = Array(s)
            return p + a.count <= chars.count && chars[p..<(p+a.count)].elementsEqual(a)
        }
        func escaped(_ p: Int) -> Bool {
            var j = p, n = 0
            while j > 0 && chars[j-1] == "\\" { n += 1; j -= 1 }
            return n % 2 == 1
        }
        func flush() { if !plain.isEmpty { result.append(.text(plain)); plain = "" } }
        while i < chars.count {
            if chars[i] == "`" && !escaped(i) {
                var end = i+1
                while end < chars.count && chars[end] == "`" { end += 1 }
                let n = end-i
                if codeTicks == 0 { codeTicks = n } else if codeTicks == n { codeTicks = 0 }
                plain += String(chars[i..<end]); i = end; continue
            }
            var pair: (String,String,Bool)?
            if codeTicks == 0 && !escaped(i) {
                if matches("$$", at: i) { pair = ("$$", "$$", true) }
                else if matches("\\[", at: i) { pair = ("\\[", "\\]", true) }
                else if matches("\\(", at: i) { pair = ("\\(", "\\)", false) }
                else if chars[i] == "$", i+1 < chars.count, !chars[i+1].isWhitespace { pair = ("$", "$", false) }
            }
            if let (open, close, display) = pair {
                let start = i + open.count
                var j = start
                while j < chars.count {
                    if !display && chars[j].isNewline { break }
                    // A second dollar starting a formula cannot close a price.
                    if open == "$", chars[j] == "$", !escaped(j), j > start,
                       chars[start].isNumber && chars[j-1].isWhitespace { j = chars.count; break }
                    if matches(close, at: j), !escaped(j), j > start,
                       (close != "$" || (!chars[j-1].isWhitespace && !matches("$$", at: j) && (j+1 == chars.count || !chars[j+1].isNumber))) { break }
                    j += 1
                }
                if j < chars.count && matches(close, at: j) && !escaped(j) && j > start {
                    let formula = String(chars[start..<j]).trimmingCharacters(in: .whitespacesAndNewlines)
                    // Avoid treating ordinary amounts such as "$5 and $10" as math.
                    let currency = open == "$" && formula.first?.isNumber == true && formula.contains(" ") && !formula.contains(where: { "=+^_\\*/<>".contains($0) })
                    if !formula.isEmpty && !currency {
                        flush(); result.append(.formula(formula, display: display)); i = j+close.count; continue
                    }
                }
                // Do not re-interpret the second dollar of an incomplete $$ block.
                plain += open; i += open.count; continue
            }
            plain.append(chars[i]); i += 1
        }
        flush()
        for i in result.indices where i > 0 {
            if case .formula(_, false) = result[i-1], case .text(let tail) = result[i] {
                result[i] = .text(tail.replacingOccurrences(of: #"^[ \t\u00a0]+(?=[,.;:!?)])"#, with: "", options: .regularExpression))
            }
        }
        return result
    }
}
