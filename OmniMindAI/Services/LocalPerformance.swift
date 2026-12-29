import Foundation

// No prompt or image data is retained. The native vision callbacks run off the main queue.
final class LocalPerformance: @unchecked Sendable {
    private let lock = NSLock()
    private let start = ProcessInfo.processInfo.systemUptime
    private var first: Double?
    private var latest: Double?
    private var count = 0
    private var loading = 0.0, processing = 0.0
    private var peak: UInt64 = 0
    private var available = UInt64.max
    private var vision = false
    func sample() {
        let used = OmniLocalVisionBridge.footprint()
        let free = OmniLocalVisionBridge.availableBytes()
        lock.lock(); defer { lock.unlock() }
        peak = max(peak, used)
        available = min(available, free)
    }
    func record(load: Double, encode: Double, tokens: Int) {
        lock.lock()
        loading = load; processing = encode; count = tokens; vision = true
        lock.unlock()
        sample()
    }
    func output() {
        lock.lock()
        let now = ProcessInfo.processInfo.systemUptime
        if first == nil { first = now }
        latest = now
        lock.unlock()
    }
    func textTokens(_ n: Int) {
        lock.lock(); defer { lock.unlock() }
        count = n
    }
    func summary() -> String {
        sample()
        lock.lock(); defer { lock.unlock() }
        guard let first else { return "Ответ не получен" }
        let seconds = (latest ?? first) - first
        var rows = [String(format:"Первый текст · %.2f с", first - start)]
        if vision { rows.append(String(format:"Модель и проектор · %.2f с\nОбработка фото и запроса · %.2f с",loading,processing)) }
        if count > 1 && seconds > 0.15 {
            rows.append(String(format:"Скорость ≈ %.1f ток./с",Double(count-1)/seconds))
        }
        if peak > 0 { rows.append(String(format:"ОЗУ приложения · до %.2f ГБ",Double(peak)/1e9)) }
        if available < UInt64.max { rows.append(String(format:"Запас памяти · от %.2f ГБ",Double(available)/1e9)) }
        let state: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: state = "нормальный"
        case .fair: state = "умеренный"
        case .serious: state = "высокий"
        case .critical: state = "критический"
        @unknown default: state = "неизвестен"
        }
        rows.append("Нагрев · " + state)
        return rows.joined(separator:"\n")
    }
}
