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
    static func ratios(model: String, video: Bool) -> [String] {
        if video { return model == grok ? ["16:9"] : ["16:9", "9:16"] + (model == kling ? ["1:1"] : []) }
        if images.contains(model) || model.hasPrefix("anymodel:") { return ["1:1", "16:9", "9:16", "3:2", "3:4", "2:3"] }
        return ["1:1", "16:9", "9:16", "4:3", "3:4"]
    }
    static func qualities(model: String) -> [String] {
        guard images.contains(model) || model.hasPrefix("anymodel:") else { return ["auto"] }
        let standard = ["auto", "low", "medium", "high"]
        guard let scale = AnyModelRegistry.shared.route(model)?.scales?["quality"] else { return standard }
        return ["auto"] + standard.dropFirst().filter { scale[$0] != nil }
    }
    static func durations(_ model: String) -> [Int] { model == kling ? [3,5,8,10,15] : [5,8,10,15] }
    static func resolutions(_ model: String) -> [String] { model == kling ? ["720p", "1080p", "4K"] : ["480p", "720p", "1080p"] }
    static func chosen<T: Equatable>(_ value: T, from options: [T]) -> T { options.contains(value) ? value : options[0] }
    static func imageBody(model: String, prompt: String, ratio: String, quality: String) -> [String: Any] {
        let sizes = ["1:1":"1024x1024", "16:9":"1536x864", "9:16":"864x1536", "3:2":"1536x1024", "2:3":"1024x1536", "3:4":"1152x1536"]
        let safeRatio = chosen(ratio, from: ratios(model: model, video: false))
        var result: [String: Any] = ["model": model, "prompt": prompt, "n": 1, "size": sizes[safeRatio] ?? "1024x1024", "response_format": "b64_json"]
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
        let res = chosen(resolution, from: resolutions(model))
        var body: [String: Any] = ["model": model, "prompt": prompt, "aspect_ratio": chosen(ratio, from: ratios(model: model, video: true)), "duration": chosen(duration, from: durations(model)), "resolution": res.lowercased()]
        if model == kling { body["generate_audio"] = audio || res == "4K" }
        return body
    }
    // Indicative public rates (USD per second, 2026-12-25), not a provider quote.
    static func estimatedVideoCost(model: String, duration: Int, resolution: String, audio: Bool) -> Double? {
        let res = chosen(resolution, from: resolutions(model))
        let seconds = Double(chosen(duration, from: durations(model)))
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
