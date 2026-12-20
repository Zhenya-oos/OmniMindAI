import Foundation

enum LiveEngineChoice: String, CaseIterable, Identifiable {
    case gemini4 = "gemini-4-live"
    case gemini38 = "gemini-3.8-live"
    case gemini38Thinking = "gemini-3.8-live-extended-thinking"
    case translate = "gemini-4-live-translate"
    case classic = "classic"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .gemini4: return "Gemini 4 Live"
        case .gemini38: return "Gemini 3.8 Live"
        case .gemini38Thinking: return "Gemini 3.8 Live Extended Thinking"
        case .translate: return "Gemini 4 Live Translate"
        case .classic: return "Классический (STT → ИИ → TTS)"
        }
    }
    var isTranslation: Bool { self == .translate }
}

enum GoogleLiveProtocol {
    static func setup(engine: LiveEngineChoice, targetLanguage: String) -> [String: Any] {
        var generation: [String: Any] = ["responseModalities": ["AUDIO"]]
        if engine.isTranslation {
            generation["translationConfig"] = ["targetLanguageCode": targetLanguage, "echoTargetLanguage": false]
        }
        var setup: [String: Any] = ["model": "models/" + engine.rawValue, "generationConfig": generation,
                                     "inputAudioTranscription": [String: Any](), "outputAudioTranscription": [String: Any]()]
        if engine.isTranslation {
            setup["realtimeInputConfig"] = ["activityHandling": "NO_INTERRUPTION"]
        } else {
            setup["systemInstruction"] = ["parts": [["text": "Ты — Омни, голосовой ассистент приложения OmniMind AI для iOS. Разработчик приложения — Евгений. Отвечай на языке пользователя. Не выдумывай факты и доступ к инструментам. Не говори, что видишь изображения: эта сессия передаёт только звук."]]]
        }
        return ["setup": setup]
    }
    static func audio(_ data: Data) -> [String: Any] {
        ["realtimeInput": ["audio": ["mimeType": "audio/pcm;rate=16000", "data": data.base64EncodedString()]]]
    }
    static let audioEnd: [String: Any] = ["realtimeInput": ["audioStreamEnd": true]]
    struct Event {
        var ready = false, interrupted = false, turnComplete = false, goAway = false
        var input = "", output = "", error: String?
        var audio: [Data] = []
    }
    static func parse(_ object: [String: Any]) -> Event {
        var event = Event()
        event.ready = object["setupComplete"] != nil
        event.goAway = object["goAway"] != nil
        if let error = object["error"] as? [String: Any] {
            let code = error["code"] as? Int ?? 500
            // Avoid logging provider payloads or credentials.
            event.error = "Google Live: HTTP \(code)"
        }
        if let content = object["serverContent"] as? [String: Any] {
            event.interrupted = content["interrupted"] as? Bool ?? false
            event.turnComplete = content["turnComplete"] as? Bool ?? false
            event.input = (content["inputTranscription"] as? [String: Any])?["text"] as? String ?? ""
            event.output = (content["outputTranscription"] as? [String: Any])?["text"] as? String ?? ""
            let parts = (content["modelTurn"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
            for part in parts where (part["thought"] as? Bool) != true {
                if let inline = part["inlineData"] as? [String: Any],
                   let mime = inline["mimeType"] as? String, mime.hasPrefix("audio/pcm"),
                   (!mime.contains("rate=") || mime.contains("rate=24000")),
                   let b64 = inline["data"] as? String, let data = Data(base64Encoded: b64), data.count % 2 == 0 {
                    event.audio.append(data)
                }
            }
        }
        return event
    }
}
