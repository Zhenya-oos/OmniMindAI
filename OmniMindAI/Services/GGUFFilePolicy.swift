import Foundation

enum GGUFFilePolicy {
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
        let regex = #"(?:UD-)?(?:IQ[1-4]_[A-Z0-9]+|Q[2-8]_(?:K(?:_[A-Z0-9]+)?|[01])|BF16|F16|F32|MXFP4)(?:_XL)?"#
        return upper.range(of: regex, options: .regularExpression).map { String(upper[$0]) }
    }
}
