import Foundation

enum StreamPresentationPolicy {
    // Coalesce bursts; never fabricate text or lose a provider correction.
    static func next(shown: String, received: String) -> String {
        guard received.hasPrefix(shown), !shown.isEmpty else { return received }
        let tail = received.dropFirst(shown.count)
        guard tail.count > 16 else { return received }
        return shown + tail.prefix(max(16, tail.count / 2))
    }
}

enum HTTPRetryPolicy {
    static func delay(status: Int, retryAfter: String?) -> Double? {
        guard status == 429 || status == 503 else { return nil }
        if let retryAfter {
            guard let seconds = Double(retryAfter), seconds >= 0, seconds <= 8 else { return nil }
            return max(0.5, seconds)
        }
        // 429 can mean daily quota: don't retry blindly without Retry-After.
        return status == 503 ? 1.5 : nil
    }
}
