import Foundation

// Inspect generated tokens only. Avoid stopping on a handful of repeated units
// in a valid list, table, or equation. Long nonperiodic output has its own cap.
public enum GenerationLimit: Equatable, Sendable {
    case repetition, time, length

    static func check(_ tokens: [Int32], elapsed: TimeInterval) -> GenerationLimit? {
        if elapsed >= 180 { return .time }
        let count = tokens.count
        if count >= 1536 { return .length }
        guard count >= 32 else { return nil }
        for period in 1...min(48, count / 5) {
            let comparisons = max(32 - period, 4 * period)
            guard count >= comparisons + period, tokens[count - 1] == tokens[count - 1 - period] else { continue }
            var same = true
            for i in 1...comparisons where tokens[count - i] != tokens[count - i - period] {
                same = false
                break
            }
            if same { return .repetition }
        }
        return nil
    }
}
