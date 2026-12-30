import Foundation

/// Local, deterministic triage: the toggle grants permission, not an instruction
/// to transmit every message. No classifier API call or hidden extra cost.
enum SearchIntentPolicy {
    static func needsSearch(_ raw: String) -> Bool {
        let q = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return false }
        func matches(_ pattern: String) -> Bool { q.range(of: pattern, options: .regularExpression) != nil }
        if matches(#"\b(?:без\s+(?:веб[- ]?)?поиска|не\s+(?:(?:надо|нужно|стоит)\s+)?(?:искать|ищи|гугли\w*|проверяй в сети|использовать (?:интернет|поиск))|не\s+выходи в (?:сеть|интернет))\b"#) { return false }
        if matches(#"^(?:как (?:ты|дела)(?: сегодня)?|сегодня мне (?:было )?(?:весело|грустно|хорошо|плохо))[\s?!.]*$"#) { return false }
        if matches(#"\b(?:я (?:и есть |сам )?(?:твой |ваш )?(?:разработчик|автор|создатель)|меня зовут|это мой профиль|мой linkedin|моя фамилия|я тебя (?:написал|создал)|my name is|i am your developer)\b"#),
           !matches(#"\b(?:найди|поищи|проверь в интернете|search for|look up)\b"#) { return false }
        // Explicit opt-out takes precedence over freshness words.
        if matches(#"(?:без (?:веб[- ]?поиска|поиска в интернете|интернета)|не (?:ищи|гугли|используй (?:поиск|интернет))|\b(?:do not|don't) (?:browse|search)\b|\bno web search\b)"#) { return false }
        if matches(#"\bнайди\s+(?:официальный\s+)?сайт\b"#) { return true }
        if matches(#"(?:найди (?:в интернете|в сети|источники|ссылки|информацию)|поищи|погугли|проверь (?:в интернете|в сети|по источникам)|перепроверь|найди (?:актуальн|последн)|проверь заново|веб[- ]?поиск|официальн\w* (?:источник|сайт|данн|документац)|(?:проверь|перепроверь|посмотри) (?:на|по) (?:сайт|официальн)|\b(?:look up|search the web|browse the web|find sources|verify online)\b|https?://)"#) { return true }
        // Writing/transformation tasks do not become research just because their text contains a date.
        if matches(#"^(?:пожалуйста[, ]+)?(?:напиши|придумай|сочини|перепиши|перефразируй|переведи|исправь (?:текст|грамматику|ошибки)|сократи|объясни (?:формулу|уравнение)|реши|вычисли|посчитай|write|draft|rewrite|translate|proofread|solve|calculate)\b"#), !matches(#"(?:актуальн\w* данн|последн\w* новост|свеж\w* данн|на основе источников|latest news|current data|recent sources)"#) { return false }
        if matches(#"^(?:привет|здравствуй|спасибо|благодарю|доброе утро|добрый вечер|как дела|как ты|hello|hi|hey|thanks|thank you)\b"#), !q.contains("?") { return false }
        if matches(#"(?:сегодня|вчера|завтра|сейчас|на данный момент|актуальн|свеж\w* (?:данн|новост)|праздник|публикаци|\bdesi\b|последн\w* (?:верси|новост|данн|обновлен|релиз)|\b(?:latest|current|today|yesterday|tomorrow|recent|now|breaking)\b|\bпогод(?:а|ы|у|е|ой|ные|ных)\b|котиров|курс валют|цена|стоимост|сколько стоит|расписани|президент|выборы|законодательств|закон\w* (?:рф|росси|ес)|\b(?:weather|price|stock price|exchange rate|schedule|election|president|release date)\b)"#) { return true }
        if matches(#"^(?:привет|здравствуй|здарова|спасибо|благодарю|доброе утро|добрый вечер|как дела|как ты|отлично|круто|понял|окей|пока|hello|hi|hey|thanks|thank you|good morning|how are you)\b"#) { return false }
        if matches(#"(?:\b(?:ios|ipados|macos|iphone|android|api|sdk|github|tavily|supabase|anymodel)\b|характеристик|документаци|совместимост|сравни\s+модел|научн\w* (?:стать|публикац|исследован)|\b(?:specifications|documentation|research papers)\b)"#) { return true }
        // Stable explanations, discussion, supplied-text tasks and simple math stay local.
        return false
    }
}
