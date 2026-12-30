import Foundation

// No prompt or image data is retained. The native vision callbacks run off the main queue.
final class LocalPerformance: @unchecked Sendable {
    private let lock = NSLock()
    private let start: Double
    private var decoding = 0.0
    private var prompt = 0, reused = 0
    init(start: Double) { self.start = start }
    private var first: Double?
    private var count = 0
    private var loading = 0.0, processing = 0.0
    private var cache = ""
    func cacheStatus(_ value: String) {
        lock.lock(); defer { lock.unlock() }
        cache = value
    }
    private var residentPeak: UInt64 = 0
    private var peak: UInt64 = 0
    private var available = UInt64.max
    private var vision = false
    func sample() {
        let used = OmniLocalVisionBridge.footprint()
        let free = OmniLocalVisionBridge.availableBytes()
        lock.lock(); defer { lock.unlock() }
        #if os(iOS)
        residentPeak = max(residentPeak, OmniLocalVisionBridge.resident())
        #endif
        peak = max(peak, used)
        available = min(available, free)
    }
    func record(load: Double, encode: Double, tokens: Int, decoding: Double) {
        lock.lock()
        loading = load; processing = encode; count = tokens; vision = true; self.decoding = decoding
        lock.unlock()
        sample()
    }
    func output(at now: Double = ProcessInfo.processInfo.systemUptime) {
        lock.lock()
        if first == nil { first = now }
        lock.unlock()
    }
    func textTokens(_ n: Int, elapsed: Double, input: Int, cached: Int, prefill: Double, load: Double) {
        lock.lock(); defer { lock.unlock() }
        count = n; decoding = elapsed; prompt = input; reused = cached
        processing = prefill; loading = load
    }
    func summary() -> String {
        sample()
        lock.lock(); defer { lock.unlock() }
        guard let first else { return "Ответ не получен" }
        let seconds = decoding
        var rows = [String(format:"До первого текста · %.2f с\nВесь запрос · %.2f с", first - start, ProcessInfo.processInfo.systemUptime - start)]
        if !vision {
            if loading > 0 { rows.append(String(format:"Загрузка в запросе · %.2f с",loading)) }
            rows.append(String(format:"Подготовка контекста · %.2f с",processing))
            if !cache.isEmpty { rows.append("KV-кэш · " + cache) }
            rows.append("Вход · \(prompt) ток., повторно использовано \(reused)")
        }
        rows.append(String(format:"Генерация · %d ток. за %.2f с",count, seconds))
        if vision { rows.append(String(format:"Модель и проектор · %.2f с\nОбработка фото и запроса · %.2f с",loading,processing)) }
        if count > 1 && seconds > 0.15 {
            rows.append(String(format:"Скорость · %.1f ток./с",Double(count-1)/seconds))
        }
        if peak > 0 { rows.append(String(format:"Footprint · до %.2f ГБ",Double(peak)/1e9)) }
        if residentPeak > 0 { rows.append(String(format:"Резидентная память · до %.2f ГБ",Double(residentPeak)/1e9)) }
        if available < UInt64.max { rows.append(String(format:"Запас процесса · от %.2f ГБ",Double(available)/1e9)) }
        #if !os(Linux)
        let state: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: state = "нормальный"
        case .fair: state = "умеренный"
        case .serious: state = "высокий"
        case .critical: state = "критический"
        @unknown default: state = "неизвестен"
        }
        rows.append("Нагрев · " + state)
        #endif
        return rows.joined(separator:"\n")
    }
}
