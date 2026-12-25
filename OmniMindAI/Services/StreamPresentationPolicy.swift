import Foundation

enum StreamPresentationPolicy {
    /// A 25 fps presentation cadence coalesces token bursts without making the UI
    /// reveal text in artificial, progressively smaller chunks.
    static let presentationIntervalNanoseconds: UInt64 = 40_000_000

    /// Coalesce larger bursts and expensive long-message layouts, without dropping text.
    static func interval(shownBytes: Int, receivedBytes: Int) -> UInt64 {
        if receivedBytes > 24_000 || receivedBytes - shownBytes > 1_000 { return 100_000_000 }
        if receivedBytes > 8_000 || receivedBytes - shownBytes > 250 { return 65_000_000 }
        return presentationIntervalNanoseconds
    }

    /// Show the newest complete provider snapshot. If a provider revises or
    /// replaces earlier text, accept that correction instead of appending to it.
    static func next(shown: String, received: String) -> String {
        return received
    }
}

enum ChatScrollFollowPolicy {
    /// Any deliberate vertical drag pauses automatic following. The user can
    /// resume it explicitly with the jump-to-latest button.
    static func shouldPauseFollowing(verticalTranslation: Double, horizontalTranslation: Double) -> Bool {
        abs(verticalTranslation) > 12 && abs(verticalTranslation) > abs(horizontalTranslation)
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
