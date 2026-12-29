import Foundation

enum SpeechChunks {
    static func split(_ text: String, limit: Int = 650) -> [String] {
        var rest = text[...]
        var chunks: [String] = []
        while !rest.isEmpty {
            let prefix = rest.prefix(max(1, limit))
            var end = prefix.endIndex
            if end != rest.endIndex {
                let tail = prefix.suffix(max(1, limit / 2))
                if let boundary = tail.lastIndex(where: { ".!?\n…".contains($0) }) ?? prefix.lastIndex(where: { $0.isWhitespace }) {
                    end = prefix.index(after: boundary)
                }
            }
            chunks.append(String(rest[..<end]))
            rest = rest[end...]
        }
        return chunks
    }
}

// One completed turn can still be waiting for either transcript.
struct LiveTranscriptBuffer {
    private(set) var input = ""
    private(set) var output = ""
    private var endedAt: TimeInterval?
    private var committed = false
    var readyForLateCommit: Bool { endedAt != nil && !committed && complete }
    private var complete: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    mutating func commit() -> (String,String)? {
        guard readyForLateCommit else { return nil }
        committed = true
        return (input,output)
    }
    mutating func accept(input newInput: String, output newOutput: String, ended: Bool,
                         interrupted: Bool, now: TimeInterval) -> (String,String)? {
        if interrupted { self = Self(); return nil }
        var previous: (String,String)?
        if let end = endedAt, !newInput.isEmpty || !newOutput.isEmpty {
            // A new question supersedes an incomplete one. Do not mix unrelated turns.
            if committed || now - end > 5 || (!newInput.isEmpty && !input.isEmpty) {
                previous = commit()
                self = Self()
            }
        }
        if !newInput.isEmpty { input = String((input + newInput).suffix(12000)) }
        if !newOutput.isEmpty { output = String((output + newOutput).suffix(12000)) }
        if ended {
            if endedAt == nil { endedAt = now }
            return previous ?? commit()
        }
        return previous
    }
}
