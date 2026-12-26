import Foundation
@main struct Update34Tests {
    static func main() {
        // 3.8 deliberately removes the specialized Riva translation route from chat.
        precondition(AnyModelCatalog.text.count == 6)
        precondition(Set(AnyModelCatalog.text).count == 6 && !AnyModelCatalog.text.contains("am/riva-translate-4b-instruct-v2"))
        precondition(AnyModelCatalog.text.contains("cx/gpt-6.2-sol"))
        precondition(AnyModelCatalog.text.contains("am/nemotron-3-nano-omni-30b-a3b-reasoning"))
        precondition(!AnyModelCatalog.text.contains(AnyModelCatalog.flux))
        precondition(AnyModelCatalog.flux == "am/flux.2-klein-4b")
        precondition(AnyModelCatalog.text.allSatisfy { AnyModelCatalog.title($0) != nil })
        precondition(AnyModelCatalog.title("not-allowed") == nil)
        let a = GoogleLiveProtocol.setup(engine: .gemini4, targetLanguage: "ru", voice: "Kore", context: "TestContext")
        let data = try! JSONSerialization.data(withJSONObject: a)
        let json = String(decoding: data, as: UTF8.self)
        precondition(json.contains("Kore") && json.contains("prebuiltVoiceConfig"))
        precondition(json.contains("TestContext"))
        precondition(json.contains("NO_INTERRUPTION"))
        let b = GoogleLiveProtocol.setup(engine: .gemini4, targetLanguage: "ru", allowInterruption: true)
        precondition(String(decoding: try! JSONSerialization.data(withJSONObject: b), as: UTF8.self).contains("START_OF_ACTIVITY_INTERRUPTS"))
        let c = GoogleLiveProtocol.setup(engine: .translate, targetLanguage: "ru", voice: "Kore", context: "TestContext")
        let trans = String(decoding: try! JSONSerialization.data(withJSONObject: c), as: UTF8.self)
        precondition(!trans.contains("TestContext") && !trans.contains("Kore"))
        let long = String(repeating: "abc👋", count: 40)
        precondition(StreamPresentationPolicy.next(shown: "", received: long) == long)
        var shown = ""
        for _ in 0..<20 { shown = StreamPresentationPolicy.next(shown: shown, received: long) }
        precondition(shown == long)
        print("Update 3.4: 15 checks passed")
    }
}
