import Foundation

enum LocalTurnPolicy {
    static func usesPreviousImage(_ question: String, recentUserTurns: Int) -> Bool {
        let q = question.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, q.count < 430 else { return false }
        let explicit = #"\b(?:на|по|с|из|в|это|этом|тот|предыдущ\w*|последн\w*)\s+(?:этом\s+|этой\s+|том\s+|прошло\w*\s+)?(?:фото\b|фотографи\w*|снимк\w*|изображени\w*|кадр\w*|скриншот\w*|картинк\w*)|\b(?:это фото|эту фотографию|этот снимок|этот скриншот|this photo|that picture|the image|the photo)\b"#
        if q.range(of:explicit, options:.regularExpression) != nil { return true }
        guard recentUserTurns <= 2 else { return false }
        let reference = #"\b(?:он|она|оно|они|его|её|ее|их|него|неё|нее|н[её]м|нём|ней|них|тут|здесь|там|это|him|her|it|its|he|she|they|their)\b"#
        let visual = #"\b(?:опиши|покажи|какого|какой|какая|какие|что|где|сколько|каков\w*|видно|видишь|сидит|стоит|лежит|выглядит|одет\w*|цвет\w*|глаз\w*|уши|хвост|слева|справа|надпись|where|what|describe|colou?r)\b"#
        guard q.range(of:#"\b(?:почему|объясни|вычисли|теори\w*|посчитай|расскажи|найди|погода|заряд|массу|небо|физик\w*)\b"#,options:.regularExpression) == nil else { return false }
        return q.range(of:reference,options:.regularExpression) != nil && q.range(of:visual,options:.regularExpression) != nil
    }
    static func fileContext(_ documents: [String], budget: Int) -> (text: String, partial: Bool) {
        guard !documents.isEmpty else { return ("",false) }
        let limit = budget / documents.count
        let partial = documents.contains { $0.count > limit }
        return (documents.map { DocumentInput.excerpt($0, limit: limit) }.joined(separator:"\n\n"), partial)
    }
}
