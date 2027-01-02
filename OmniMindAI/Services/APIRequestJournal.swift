import Foundation

struct APIJournalEntry: Identifiable {
    let id = UUID()
    let started: Date
    let provider: String
    let purpose: String
    let requested: String
    var actual: String? = nil
    var input: Int? = nil
    var output: Int? = nil
    var costUSD: Double? = nil
    var status = "Не завершён / ошибка"
    var firstText: TimeInterval?
    var headersTime:TimeInterval?
    var lineTime:TimeInterval?
    var transitions = [String]()
    var textUpdates = 0
    var elapsed: TimeInterval = 0
}
final class APIRequestJournal {
    static let shared = APIRequestJournal()
    private let lock = NSLock()
    private var rows: [APIJournalEntry] = []
    private var events = [(Date,String)]()
    func phase(_ name:String) {
        lock.lock(); defer { lock.unlock() }
        events.append((Date(),name))
        if events.count > 30 { events.removeFirst() }
    }
    func snapshot() -> [APIJournalEntry] { lock.lock(); defer { lock.unlock() }; return rows.reversed() }
    func clear() { lock.lock(); defer { lock.unlock() }; rows.removeAll() }
    func append(_ item: APIJournalEntry) { lock.lock(); defer { lock.unlock() }; var row = item
        row.transitions = events.filter { $0.0 >= item.started }.map { "\($0.1) +\(Int($0.0.timeIntervalSince(item.started)))с" }
        rows.append(row); if rows.count > 200 { rows.removeFirst(rows.count - 200) } }
}
final class APIRequestTrace {
    private var entry: APIJournalEntry
    init(provider: String, purpose: String, model: String) { entry = APIJournalEntry(started: Date(), provider: provider, purpose: purpose, requested: Self.safe(model) ?? "—") }
    static func safe(_ value: String?) -> String? {
        guard let value, value.range(of: #"^[a-zA-Z0-9._:/-]{1,210}$"#, options: .regularExpression) != nil else { return nil }; return value
    }
    @discardableResult func read(_ json: [String: Any]) -> String? {
        var changed: String?
        let raw = (json["model"] ?? json["modelVersion"]) as? String
        if raw != entry.actual, let actual = Self.safe(raw) { entry.actual = actual; changed = actual }
        if let usage = json["usageMetadata"] as? [String: Any] {
            if let input = usage["promptTokenCount"] as? Int, input >= 0 { entry.input = input }
            if let output = usage["candidatesTokenCount"] as? Int, output >= 0 { entry.output = output }
        }
        if let usage = json["usage"] as? [String: Any] {
            if let input = usage["prompt_tokens"] as? Int, input >= 0 { entry.input = input }
            if let output = usage["completion_tokens"] as? Int, output >= 0 { entry.output = output }
            if let cost = usage["cost"] as? Double, cost.isFinite, cost >= 0, entry.provider == "OpenRouter" { entry.costUSD = cost }
        }
        return changed
    }
    func responseHeaders() {
        if entry.headersTime == nil { entry.headersTime = Date().timeIntervalSince(entry.started) }
    }
    func receivedLine() {
        if entry.lineTime == nil { entry.lineTime = Date().timeIntervalSince(entry.started) }
    }
    func textUpdate() {
        if entry.firstText == nil { entry.firstText = Date().timeIntervalSince(entry.started) }
        entry.textUpdates += 1
    }
    func success() { entry.status = "Успех" }
    func finish() { if Task.isCancelled { entry.status = "Отменён" }; entry.elapsed = Date().timeIntervalSince(entry.started); APIRequestJournal.shared.append(entry) }
}
