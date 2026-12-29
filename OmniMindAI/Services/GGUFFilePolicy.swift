import Foundation

enum GGUFFilePolicy {
    static func isProjector(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("mmproj") || lower.contains("projector")
    }
    static func isGemma3Vision(_ name: String, architecture: String? = nil) -> Bool {
        let n = name.lowercased().replacingOccurrences(of: "_", with: "-")
        let gemma3 = architecture?.lowercased() == "gemma3" || n.contains("gemma-3-") || n.contains("gemma3-")
        // Gemma 3 1B is text-only; 4B is the first tested target. Avoid
        // 12B/27B on iPhones until the memory path is device-verified.
        return gemma3 && n.range(of: #"(?:^|[-.])4b(?:[-.]|$)"#, options: .regularExpression) != nil
    }
    static func bonsai2(_ name: String) -> Bool {
        name.lowercased().range(of: #"bonsai[-_ ]?2(?:[-_. ]|$)"#, options: .regularExpression) != nil
    }

    static func unsupportedReason(_ name: String) -> String? {
        guard bonsai2(name), !isProjector(name) else { return nil }
        let n = name.lowercased()
        if n.contains("dflash") { return "DFlash — вспомогательная модель. Её нельзя запускать отдельно." }
        if n.contains("pq2_0") || n.contains("ptq1_0") {
            return "Для этой упаковки нужен движок PrismML. Для Bonsai 2 9B выберите файл Q2_0 без префикса P."
        }
        return nil
    }

    static func component(_ name: String, size: Int64 = 0) -> String? {
        let lower = name.lowercased()
        if lower.range(of: #"-\d{5}-of-\d{5}\.gguf$"#, options: .regularExpression) != nil { return "Часть многотомной модели" }
        if lower.contains("mmproj") || lower.contains("projector") || lower.contains("vision-encoder") || lower.contains("vision_encoder") || lower.contains("clip-model") { return "Визуальный проектор / энкодер" }
        if lower.range(of: #"(^|[-_./])(?:lora|adapter|qlora)([-_./]|$)"#, options: .regularExpression) != nil { return "LoRA / адаптер" }
        if size > 0 && size < 150_000_000 && lower.range(of: #"(?:[3-9]|[1-9][0-9]+)b(?:[-_.]|$)"#, options: .regularExpression) != nil { return "Размер не соответствует заявленной модели" }
        if size > 0 && size < 1_500_000_000 && lower.range(of: #"(?:[1-9][0-9]+)b(?:[-_.]|$)"#, options: .regularExpression) != nil { return "Возможно, отдельный компонент" }
        return nil
    }
    static func quant(_ name: String) -> String? {
        let upper = name.uppercased()
        if upper.contains("PTQ1_0") { return "PTQ1_0" }
        if upper.contains("PQ2_0") { return "PQ2_0" }
        let regex = #"(?:UD-)?(?:IQ[1-4]_[A-Z0-9]+|Q[2-8]_(?:K(?:_[A-Z0-9]+)?|[01])|BF16|F16|F32|MXFP4)(?:_XL)?"#
        return upper.range(of: regex, options: .regularExpression).map { String(upper[$0]) }
    }
}
