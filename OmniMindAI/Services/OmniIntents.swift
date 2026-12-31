import Foundation

extension OmniCapture {
    static func allowed(_ s: String) -> Bool {
        guard s.count <= 4000, !s.contains("\n"), !s.contains("\r"),
              s.range(of: #"(?i)не (?:надо )?(?:запомина|сохраня)|не помни|забудь|do not (?:remember|save)|don't (?:remember|save)|\b(?:шучу|шутка|допустим|представь|если бы|вымышлен|цитата|например|pretend|imagine|hypothetically)\b|[«»“”"]"#,options:.regularExpression) == nil else { return false }
        return s.components(separatedBy:CharacterSet(charactersIn:".!?;")).allSatisfy {
            let t = $0.trimmingCharacters(in:.whitespaces)
            return t.count < 2 || safe(t)
        } && !s.contains("://")
    }

    // A deliberate local note still works offline without starting an inference.
    static func notes(_ command: String) -> [OmniFact] {
        guard let prefix = command.range(of:#"(?i)^(?:омни[, ]+\s*)?(?:запомни(?:,? что)?|remember(?: that)?)[,: ]+\s*"#,options:.regularExpression) else { return [] }
        let text = String(command[prefix.upperBound...])
        guard allowed(text) else { return [] }
        let pieces = text.components(separatedBy:CharacterSet(charactersIn:".!;"))
            .map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard pieces.count <= 10, pieces.allSatisfy({ safe($0) && !$0.contains("?") }) else { return [] }
        return pieces.map { line in
            var fact = detect(line,auto:true) ?? OmniFact(text:line,kind:.fact)
            fact.automatic = false
            return fact
        }
    }
}

enum OmniTime {
    // The automatic path never invents a time for a missing or invalid schedule.
    static func parse(_ command: String, chat: UUID, now: Date = Date(), calendar: Calendar = .current) -> OmniReminder? {
        var body = command.replacingOccurrences(of:#"(?i)^(?:омни[, ]+\s*)?(?:напомни(?: мне)?|remind me)[, ]+\s*(?:пожалуйста[, ]+)?"#,with:"",options:.regularExpression)
        guard body != command, body.count <= 350 else { return nil }
        func take(_ pattern:String) -> [String]? {
            guard let re = try? NSRegularExpression(pattern:pattern,options:.caseInsensitive),
                  let m = re.firstMatch(in:body,range:NSRange(body.startIndex...,in:body)),
                  let r = Range(m.range,in:body) else { return nil }
            let values = (0..<m.numberOfRanges).map { i in Range(m.range(at:i),in:body).map { String(body[$0]).lowercased() } ?? "" }
            body.replaceSubrange(r,with:" ")
            return values
        }
        let numbers = ["один","два","три","четыре","пять","шесть","семь","восемь","девять","десять","одиннадцать","двенадцать","пятнадцать","двадцать","тридцать","сорок"]
        for (i,word) in numbers.enumerated() where body.lowercased().contains(word) {
            let value = i < 12 ? i + 1 : [15,20,30,40][i-12]
            body = body.replacingOccurrences(of:#"(?i)\b(через|в|к)\s+"# + word + #"\b"#,with:"$1 " + String(value),options:.regularExpression)
        }
        var cadence = OmniCadence.once
        if take(#"\b(?:каждый день|ежедневно|daily)\b"#) != nil { cadence = .daily }
        if take(#"\b(?:каждую неделю|еженедельно|weekly)\b"#) != nil { cadence = .weekly }
        let date: Date
        if let m = take(#"\b(?:через|in)\s+(?:(\d{1,4}|пол|полтора|пару)\s*)?(минут(?:у|ы)?|мин|час(?:а|ов)?|ч|hours?|minutes?|mins?)\b"#) {
            let n: Double = Double(m[1]) ?? (["пол":0.5,"полтора":1.5,"пару":2.0][m[1]] ?? 1)
            guard n > 0 else { return nil }
            let minutes = m[2].hasPrefix("мин") || m[2].hasPrefix("min")
            var seconds = n * (minutes ? 60 : 3600)
            if !minutes, let extra = take(#"\b(\d{1,2})\s*(?:минут(?:у|ы)?|мин)\b"#), let add = Int(extra[1]) {
                guard add < 60 else { return nil }
                seconds += Double(add * 60)
            }
            date = now.addingTimeInterval(seconds)
        } else {
            let day = take(#"\b(сегодня|завтра|послезавтра|today|tomorrow)\b"#)?[1]
            let weekday = take(#"\b(?:в|во|каждую|каждый|по)\s+(воскресенье|понедельник|вторник|среду|четверг|пятницу|субботу)\b"#)
            var exact = take(#"\b(?:на\s+)?([0-3]?\d)\.([01]?\d)(?:\.(\d{4}))?\b"#)
            if exact == nil, let named = take(#"\b(?:на\s+)?([0-3]?\d)\s+(января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря)(?:\s+(\d{4}))?\b"#),
               let month = "января февраля марта апреля мая июня июля августа сентября октября ноября декабря".split(separator:" ").firstIndex(of:Substring(named[2])) {
                exact = [named[0],named[1],String(month+1),named[3]]
            }
            guard [day != nil, weekday != nil, exact != nil].filter({$0}).count <= 1 else { return nil }
            var offset = ["завтра":1,"tomorrow":1,"послезавтра":2][day ?? ""] ?? 0
            if let w = weekday, let index = ["воскресенье","понедельник","вторник","среду","четверг","пятницу","субботу"].firstIndex(of:w[1]) {
                offset = (index + 1 - calendar.component(.weekday,from:now) + 7) % 7
                if w[0].hasPrefix("кажд") { cadence = .weekly }
            }
            guard let time = take(#"\b(?:(?:в|к|на|at)\s+([0-9]{1,2})(?::([0-9]{2}))?|([0-9]{1,2}):([0-9]{2}))(?![:\d])\s*(утра|вечера|дня|ночи|pm|am)?\b"#),
                  var h = Int(time[1]+time[3]), h < 24 else { return nil }
            let minute = Int(time[2]+time[4]) ?? 0
            guard minute < 60 else { return nil }
            if ["вечера","дня","pm"].contains(time[5]) && h < 12 { h += 12 }
            if ["ночи","am"].contains(time[5]) && h == 12 { h = 0 }
            guard let base = calendar.date(byAdding:.day,value:offset,to:now) else { return nil }
            var c = calendar.dateComponents([.year,.month,.day],from:base)
            if let exact {
                c.day = Int(exact[1]); c.month = Int(exact[2]); c.year = Int(exact[3]) ?? c.year
                if exact[3].isEmpty, let month = c.month, month < calendar.component(.month,from:now) {
                    c.year = calendar.component(.year,from:now) + 1
                }
            }
            c.hour = h; c.minute = minute; c.second = 0
            guard var d = calendar.date(from:c), calendar.date(d,matchesComponents:c) else { return nil }
            if d <= now {
                guard day == nil, exact == nil,
                      let next = calendar.date(byAdding:.day,value:weekday == nil ? 1 : 7,to:d) else { return nil }
                d = next
            }
            date = d
        }
        let title = body.split(whereSeparator:\.isWhitespace).joined(separator:" ").trimmingCharacters(in:CharacterSet(charactersIn:" ,:"))
        guard (2...300).contains(title.count), title.range(of:#"(?i)\b(?:через|сегодня|завтра|послезавтра|кажд\w+|утром|вечером|январ\w+|феврал\w+|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря|в \d+|\d+:\d+|\d+ минут\w*)\b"#,options:.regularExpression) == nil else { return nil }
        return OmniReminder(title:title,next:date,cadence:cadence,chat:chat)
    }
}
