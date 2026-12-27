import Foundation

enum AnyModelRequestPolicy {
    static func textPart(_ text: String) -> [String: Any] { ["type": "text", "text": text] }
    static func imagePart(mime: String, base64: String) -> [String: Any] {
        ["type": "image_url", "image_url": ["url": "data:\(mime);base64,\(base64)"]]
    }
    static func chatBody(model: String, rows: [[String: Any]], streaming: Bool) -> [String: Any] {
        var body: [String: Any] = ["model": model, "messages": rows]
        if streaming { body["stream"] = true; body["stream_options"] = ["include_usage": true] }
        return body
    }
    static func errorDetail(_ data: Data, key: String) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let nested = obj["error"] as? [String: Any]
        guard var value = nested?["message"] as? String ?? obj["error"] as? String ?? obj["message"] as? String ?? obj["detail"] as? String else { return nil }
        if !key.isEmpty { value = value.replacingOccurrences(of: key, with: "[redacted]") }
        value = value.replacingOccurrences(of: #"(?i)(bearer\s+|(?:sk|am)-)[A-Za-z0-9._-]+"#, with: "[redacted]", options: .regularExpression)
        value = value.replacingOccurrences(of: #"data:[^\s"]+"#, with: "[data]", options: .regularExpression)
        return String(value.prefix(500))
    }
}
