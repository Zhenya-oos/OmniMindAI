import Foundation

/// Media capabilities from the supplied provider catalog. Request field names for
/// optional video controls require a live API contract check (see release notes).
enum MediaGenerationPolicy {
    static let videoEnabled = false // No paid video requests in 3.8.
    static let fibo = "anymedia/fibo-2", fiboLite = "anymedia/fibo-lite", gptImage = "cx/gpt-image-2.5"
    static let grok = "xai/grok-imagine-video-1.5", kling = "anymedia/kling-3.0"
    static let images = [AnyModelCatalog.flux, fibo, fiboLite, gptImage]
    static let videos = [grok, kling]
    static func merged(_ existing: [String], with additions: [String]) -> [String] {
        var seen = Set<String>(); return (existing + additions).filter { seen.insert($0).inserted }
    }
    // Shared picker suggestions. Billing data never restricts request parameters.
    private static let formats = ["1:1", "16:9", "9:16", "3:2", "3:4", "2:3", "4:3"]
    static func ratios(model: String, video: Bool) -> [String] { formats }
    static func qualities(model: String) -> [String] { ["auto", "low", "medium", "high"] }
    static func durations(_ model: String) -> [Int] { [3,5,8,10,15] }
    static func resolutions(_ model: String) -> [String] { ["480p", "720p", "1080p", "4K"] }

    private static func imageSize(_ ratio: String) -> String {
        let sizes = ["1:1":"1024x1024", "16:9":"1536x864", "9:16":"864x1536", "3:2":"1536x1024",
                     "4:3":"1152x864", "3:4":"864x1152", "2:3":"1024x1536"]
        if let size = sizes[ratio] { return size }
        let parts = ratio.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]),
              w > 0, h > 0, max(w,h) <= Int.max / 16 else { return ratio }
        var a = w, b = h
        while b != 0 { (a,b) = (b,a % b) }
        let unit = max(1, 96 / max(w/a,h/a)) * 16
        return "\(w/a * unit)x\(h/a * unit)"
    }
    static func chosen<T: Equatable>(_ value: T, from options: [T]) -> T { options.contains(value) ? value : options[0] }
    static func imageBody(model: String, prompt: String, ratio: String, quality: String) -> [String: Any] {
        var result: [String: Any] = ["model": model, "prompt": prompt, "n": 1, "size": imageSize(ratio), "response_format": "b64_json"]
        if quality != "auto", qualities(model: model).contains(quality) { result["quality"] = quality }
        return result
    }
    static func editBody(model: String, prompt: String, ratio: String, quality: String, mime: String, base64: String) -> [String: Any] {
        var body = imageBody(model: model, prompt: prompt, ratio: ratio, quality: quality)
        body["images"] = [["image_url": "data:\(mime);base64,\(base64)"]]
        return body
    }
    static func estimatedImageTokens(model: String, ratio: String, quality: String) -> Double? {
        guard let route = AnyModelRegistry.shared.route(model), route.kind == "image", route.knownPrice,
              let base = route.base, let coefficient = route.output else { return nil }
        if route.free { return 0 }
        let body = imageBody(model: model, prompt: "", ratio: ratio, quality: quality)
        guard let scales = route.scales, scales["resolution"] == nil,
              let size = body["size"] as? String, let s = scales["size"]?[size],
              let q = scales["quality"]?[(body["quality"] as? String) ?? "auto"],
              s.isFinite, q.isFinite, s >= 0, q >= 0 else { return nil }
        let total = ceil((base * s * q).rounded() * coefficient)
        return total.isFinite ? total : nil
    }
    static func videoBody(model: String, prompt: String, ratio: String, duration: Int, resolution: String, audio: Bool) -> [String: Any] {
        return ["model": model, "prompt": prompt, "aspect_ratio": ratio, "duration": duration,
                "resolution": resolution.lowercased(), "generate_audio": audio]
    }
    // Indicative public rates (USD per second, 2026-12-25), not a provider quote.
    static func estimatedVideoCost(model: String, duration: Int, resolution: String, audio: Bool) -> Double? {
        guard duration > 0 else { return nil }
        let res = resolution.lowercased()
        let seconds = Double(duration)
        if model == grok, let rate = ["480p":0.01, "720p":0.0175, "1080p":0.03125][res] { return rate * seconds }
        if model == kling, res == "720p", !audio { return 0.042 * seconds }
        return nil
    }
    static func secureURL(_ raw: String) -> URL? {
        guard let u = URL(string: raw), u.scheme == "https", u.host != nil, u.user == nil, u.password == nil else { return nil }; return u
    }
    static func statusURL(_ raw: String) -> URL? {
        guard let u = URL(string: raw, relativeTo: URL(string: "https://anymodel.org"))?.absoluteURL, let safe = secureURL(u.absoluteString), safe.host == "anymodel.org", safe.port == nil else { return nil }; return safe
    }
    static func videoURL(_ obj: [String: Any]) -> URL? {
        for name in ["video_url", "url"] { if let raw = obj[name] as? String, let url = secureURL(raw) { return url } }
        for name in ["video", "output", "result", "data"] {
            if let nested = obj[name] as? [String: Any], let url = videoURL(nested) { return url }
            if let items = obj[name] as? [[String: Any]] { for item in items { if let url = videoURL(item) { return url } } }
        }
        return nil
    }
}

extension MediaGenerationPolicy {
    // Resolve only the current request. Never mutate the studio's defaults.
    private static func lastMatch(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).last,
              let range = Range(m.range(at: 1), in: text) else { return nil }
        return String(text[range]).lowercased()
    }

    static func requestedRatio(_ text: String) -> String? {
        let pattern = #"(?<![\d:])([1-9]\d?\s*[：:]\s*[1-9]\d?)(?![\d:])"#
        if let match = lastMatch(pattern, in: text) {
            return match.filter { !$0.isWhitespace }.replacingOccurrences(of: "：", with: ":")
        }
        guard let word = lastMatch(#"\b(вертикальн\w*|горизонтальн\w*|широкоформатн\w*|квадратн\w*|portrait|landscape|square|vertical|horizontal)\b(?=\s+(?:кадр|видео|ролик|изображени|фото|картинк|формат|ориентаци|image|video|format)|\s*[,!.]|\s*$)"#, in: text) else { return nil }
        if word.hasPrefix("квадрат") || word == "square" { return "1:1" }
        return word.hasPrefix("вертик") || ["portrait","vertical"].contains(word) ? "9:16" : "16:9"
    }

    static func requestedQuality(_ text: String) -> String? {
        guard let q = lastMatch(#"\b((?:максимальн\w*|высок\w*|средн\w*|низк\w*|автоматическ\w*)\s+(?:качеств\w*|разрешени\w*)|(?:high|medium|low|auto)[ -]quality|(?:качество|разрешение|quality)\s*[=:]?\s*(?:максимальное|высокое|среднее|низкое|авто|auto|high|medium|low)|быстрый черновик)\b"#, in: text) else { return nil }
        if q.contains("авто") || q.contains("auto") { return "auto" }
        if q.contains("средн") || q.contains("medium") { return "medium" }
        if q.contains("низк") || q.contains("low") || q.contains("черновик") { return "low" }
        return "high"
    }

    static func chatImageSettings(_ text: String, previous: String?, model: String, ratio: String, quality: String) -> (ratio: String, quality: String) {
        let r = requestedRatio(text) ?? previous.flatMap { requestedRatio($0) }
        let q = requestedQuality(text) ?? previous.flatMap { requestedQuality($0) }
        return (r ?? ratio, q ?? quality)
    }

    static func requestedVideoResolution(_ prompt: String, model: String) -> String? {
        let pixels = lastMatch(#"\b(\d{3,4}[pр]|\d+[kк]|full\s*hd|uhd|hd)\b"#, in: prompt)
        let levels = resolutions(model)
        return pixels.map { value -> String in
            if value == "hd" { return "720p" }
            if value.hasPrefix("full") { return "1080p" }
            if value == "uhd" { return "4K" }
            return String(value.dropLast()) + (value.hasSuffix("p") || value.hasSuffix("р") ? "p" : "K")
        } ?? (requestedQuality(prompt) == "high" ? levels.last : nil)
    }

    static func videoRequestBody(model: String, prompt: String, ratio: String, duration: Int, resolution: String, audio: Bool) -> [String: Any] {
        let r = requestedRatio(prompt) ?? ratio
        let seconds = lastMatch(#"(?<![\d.,])(\d{1,6})\s*(?:с|сек|секунд[аыу]?|s|sec|seconds?)\b"#, in: prompt).flatMap { Int($0) }
        let d = seconds ?? duration
        let res = requestedVideoResolution(prompt, model: model)
        let size = res ?? resolution
        let sound = lastMatch(#"\b(без\s+(?:звука|аудио)|со?\s+(?:звуком|аудио)|silent|without audio|with audio|no audio)\b"#, in: prompt)
        let enabled = sound.map { $0.hasPrefix("с") || $0 == "with audio" } ?? audio
        return videoBody(model: model, prompt: prompt, ratio: r, duration: d, resolution: size, audio: enabled)
    }
}
