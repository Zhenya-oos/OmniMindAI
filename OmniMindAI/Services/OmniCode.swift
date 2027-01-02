import Foundation

// The chat is the version log. A revision never points to another chat or to a
// global "latest" file. Binary attachments follow the existing history policy.
struct CodeRevision: Identifiable {
    let id: UUID
    let projectID: UUID
    let time: Date
    let name: String
    let files: [ChatAttachment]
    let legacy: GeneratedDocument?

    init?(_ message: ChatMessage) {
        let items = message.attachments ?? []
        let archive = items.first { $0.mimeType == "application/zip" }
        let doc = message.generatedDocuments?.first { $0.format == .zip }
        let inputs = items.filter(OmniCode.isSource)
        guard doc != nil || archive != nil || !inputs.isEmpty else { return nil }
        id = message.id
        projectID = message.projectID ?? message.id
        time = message.timestamp
        legacy = doc
        files = (archive.map { [$0] } ?? []) + inputs
        name = doc?.displayTitle ?? archive?.fileName ?? (inputs.count == 1 ? inputs[0].fileName : "Исходники · \(inputs.count)")
    }
    func load(query: String = "", limit: Int = 64000) throws -> ProjectArchive {
        let data: Data
        if let legacy {
            data = try Data(contentsOf:legacy.fileURL,options:.mappedIfSafe)
        } else {
            var entries = [ProjectArchive.Member]()
            if let file = files.first, file.mimeType == "application/zip" {
                guard let bytes = file.binaryBytes else { throw DocumentInput.problem("ZIP недоступен. Прикрепи его ещё раз.") }
                let base = try ProjectArchive(bytes:bytes,query:query,limit:limit)
                if files.count == 1 { return base }
                entries = base.members
            }
            let extra = try files.filter(OmniCode.isSource).map { file -> ProjectArchive.Member in
                guard let bytes = file.binaryBytes ?? file.textContent.map({ Data($0.utf8) }) else {
                    throw DocumentInput.problem("Не удалось прочитать исходник.")
                }
                return .init(path:file.fileName,data:bytes,mode:0o100644)
            }
            data = try OmniCode.zip(entries + extra)
        }
        return try ProjectArchive(bytes:data,query:query,limit:limit)
    }
}

enum OmniCode {
    typealias Entry = ProjectArchive.Member
    static let copyType = "application/x-omni-copy"
    static let sourceType = "application/x-omni-source"
    static let changesType = "application/x-omni-changes"
    static let instruction = """

    Omni Code создаёт файлы и ZIP прямо в чате. Для нового проекта дай короткое описание и полное содержимое КАЖДОГО файла отдельным блоком Markdown. Первая строка блока имеет вид ```swift path=Sources/Main.swift (язык и относительный путь с расширением), затем исходник, затем отдельная строка ```. Не вставляй пути внутрь кода. Без пропусков, заглушек и инструкций по копированию. Для браузерных игр используй index.html, локальные ресурсы и управление касанием. Нельзя утверждать, что код запущен или протестирован. Если нужен только анализ, ответь текстом.
    """
    static func isSource(_ file: ChatAttachment) -> Bool {
        if file.mimeType == sourceType { return true }
        return file.mimeType == "text/plain" && file.textContent != nil && isCodePath(file.fileName)
    }
    static func isCodePath(_ name:String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return !["txt","md","csv","tsv","log","srt","vtt","mdx"].contains(ext) && ProjectArchive.source(name)
    }
    static func inputSource(_ data:Data, name:String) -> ChatAttachment? {
        // Source files use the same paged reader as projects, not the document excerpt limit.
        guard isCodePath(name),
              !data.contains(0), String(data:data,encoding:.utf8) != nil else { return nil }
        return file(name,sourceType,data)
    }
    static func isOutput(_ file: ChatAttachment) -> Bool {
        [sourceType,copyType,changesType,"application/zip"].contains(file.mimeType)
    }
    static func matches(_ text:String,_ pattern:String) -> Bool {
        text.range(of:pattern,options:[.regularExpression,.caseInsensitive]) != nil
    }
    static func wantsCode(_ text:String) -> Bool {
        let topic = #"\b(?:код(?:а|ом)?|исходник\w*|скрипт\w*|программ[уы]|проект(?:а|ом)?|бот(?:а)?|игр[уы]|сайт\w*|лендинг\w*|веб-?страниц\w*|приложение|html|python|swift|javascript|typescript|website|game|code|script|source|webapp)\b|\.(?:py|js|ts|swift|go|rs|html|css|cpp|sql|json|yaml)\b"#
        return matches(text,topic) && (ProjectArchive.wantsEdits(text) || matches(text,#"\b(?:создай|сгенерируй|разработай|сверстай|выдай|выдать|дай|файл\w*|write|create|build|generate|make|save)\b"#))
    }
    static func transfer(_ text:String) -> Bool {
        matches(text,#"\b(?:файлом|файл(?:е|ы)?|архив\w*|zip|file|download|скачать)\b"#)
        && matches(text,#"\b(?:выдать|выдай|пришли|отправь|сохрани|скинь|упакуй|верни|дай|экспортируй|send|save|export|download|код файлом)\b"#)
        && !matches(text,#"\b(?:сделай|напиши|перепиши|добав\w*|создай|переделай|исправ\w*|поправ\w*|обнови|измени|измени[ть]+|удали|замени|реализуй|сгенерируй|write|edit|add|fix|create|change|update)\b"#)
    }
    static func changesOnly(_ text:String) -> Bool {
        matches(text,#"(?:только|отдельно|архив|zip).{0,35}(?:измен[её]нн|правк|исправленн)|changes\s*only|only\s*changed"#)
    }
    static func deletes(_ text:String) -> Bool {
        matches(text,#"\b(?:удали\w*|убери|delete|remove)\b"#) && !matches(text,#"\b(?:не\s+(?:удал\w*|убирай)|без удаления|do not delete)\b"#)
    }
    static func refers(_ text:String) -> Bool {
        matches(text,#"\b(?:архив\w*|zip|проект\w*|исходник\w*|этот код|в коде|игр[еу]|archive|project|[\w.-]+\.[a-z0-9]{1,10})\b"#)
    }
    static func newProject(_ text:String) -> Bool {
        matches(text,#"\b(?:с нуля|новый проект|новую игру|new project|from scratch)\b"#)
    }
    static func readOnly(_ text:String) -> Bool {
        !ProjectArchive.wantsEdits(text) && matches(text,#"\b(?:объясни|проверь|оцени|изучи|покажи|проанализируй|разбери|посмотри|как|почему|зачем|что|анализ|без правок|review|explain|check)\b"#)
        || matches(text,#"(?:только анализ|не (?:меняй|исправляй|редактируй|трогай)|без (?:изменений|правок)|do not edit|review only)"#)
    }
    static func suggested(_ tag:String, index:Int = 0) -> String {
        if let p = path(tag) { return p }
        let language = tag.split(whereSeparator:\.isWhitespace).first.map { $0.lowercased() } ?? ""
        let names = ["html":"index.html","css":"style.css","javascript":"main.js","js":"main.js",
                     "ts":"main.ts","typescript":"main.ts","python":"main.py","py":"main.py","swift":"main.swift",
                     "c++":"main.cpp","cpp":"main.cpp","c#":"main.cs","csharp":"main.cs","kotlin":"Main.kt",
                     "java":"Main.java","rust":"main.rs","ruby":"main.rb","bash":"run.sh","shell":"run.sh",
                     "markdown":"README.md","yaml":"config.yaml","json":"data.json","sql":"query.sql"]
        let ext = matches(language,#"^[a-z][a-z0-9]{0,11}$"#) ? language : "txt"
        let base = names[language] ?? "main." + ext
        if index == 0 { return base }
        return (base as NSString).deletingPathExtension + "-\(index+1)." + (base as NSString).pathExtension
    }
    static func path(_ tag:String) -> String? {
        var name = tag.trimmingCharacters(in:.whitespaces)
        if let key = name.range(of:"path=") { name = String(name[key.upperBound...]) }
        else if let last = name.split(whereSeparator:\.isWhitespace).last, last.contains(".") { name = String(last) }
        else { return nil }
        return name.trimmingCharacters(in:CharacterSet(charactersIn:" \"'"))
    }
    struct Output {
        let summary:String
        let entries:[Entry]
    }
    // Parse complete fences only. A partial response must not replace a project.
    static func parse(_ raw:String) throws -> Output? {
        let lines = raw.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n")
        var data = [Entry](), summary = [String](), body = [String]()
        var fence = "", tag = ""
        var counters = [String:Int]()
        for line in lines {
            let t = line.trimmingCharacters(in:.whitespaces)
            if !fence.isEmpty {
                if t != fence { body.append(line); continue }
                let base = suggested(tag)
                let number = counters[base,default:0]
                let name = suggested(tag,index:number)
                counters[base] = number+1
                let content = body.joined(separator:"\n")
                data.append(Entry(path:name,data:Data(content.utf8),mode:0o100644))
                body = []
                fence = ""
            } else if t.hasPrefix("```") || t.hasPrefix("~~~") {
                fence = String(t.prefix { $0 == t.first! })
                tag = String(t.dropFirst(fence.count)).trimmingCharacters(in:.whitespaces)
            } else { summary.append(line) }
        }
        guard fence.isEmpty, !raw.contains("⚠️ Ответ достиг лимита"), !raw.contains("⚠️ Поток завершился"),
              !raw.contains("⚠️ Достигнут лимит"), !raw.contains("⚠️ Ответ прерван") else {
            throw DocumentInput.problem("Ответ оборвался. Новая версия не создана.")
        }
        if data.isEmpty {
            let html = raw.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
            guard (html.hasPrefix("<!doctype html") || html.hasPrefix("<html")), html.hasSuffix("</html>") else { return nil }
            data = [Entry(path:"index.html",data:Data(raw.utf8),mode:0o100644)]
            summary = []
        }
        guard data.contains(where:{ !$0.data.isEmpty }) else { throw DocumentInput.problem("В файлах нет кода.") }
        try check(data)
        return Output(summary:summary.joined(separator:"\n").trimmingCharacters(in:.whitespacesAndNewlines),entries:data)
    }


    static func check(_ entries:[Entry]) throws {
        guard !entries.isEmpty, entries.count <= 8192,
              entries.reduce(0,{ $0 + $1.data.count }) <= 64 * 1024 * 1024 else { throw DocumentInput.problem("Проверь размер проекта и число файлов.") }
        var names = Set<String>(), dirs = Set<String>()
        for item in entries {
            try ProjectArchive.validate(item.path,names:&names,directories:&dirs)
        }
        guard !entries.contains(where:{ dirs.contains($0.path.lowercased()) }) else { throw DocumentInput.problem("Конфликт имён файлов и каталогов.") }
    }
    static func zip(_ entries:[Entry]) throws -> Data {
        try check(entries)
        return MinimalZipWriter.buildArchive(entries:entries.map { ($0.path,$0.data) },
            modes:Dictionary(uniqueKeysWithValues:entries.map { ($0.path,$0.mode) }),
            compressed:Dictionary(uniqueKeysWithValues:entries.compactMap { e in e.deflate.map { (e.path,$0) } }))
    }
    static func file(_ name:String,_ type:String,_ data:Data) -> ChatAttachment {
        ChatAttachment(fileName:name,mimeType:type,base64Data:data.base64EncodedString(),textContent:nil)
    }
    static func artifact(_ entries:[Entry],forceZIP:Bool = false) throws -> ChatAttachment {
        try check(entries)
        guard entries.contains(where:{ !$0.path.hasSuffix("/") && ProjectArchive.source($0.path) && text($0) != nil }) else {
            throw DocumentInput.problem("Проект должен содержать хотя бы один доступный исходник UTF-8.")
        }
        if !forceZIP, entries.count == 1, let first = entries.first, !first.path.contains("/"), first.mode & 0o111 == 0 {
            return file(first.path,sourceType,first.data)
        }
        return try file("Project.zip","application/zip",zip(entries))
    }
    static func text(_ entry:Entry) -> String? {
        guard !entry.path.hasSuffix("/"), !entry.data.contains(0) else { return nil }
        return String(data:entry.data,encoding:.utf8)
    }
    static func replacing(_ entries:[Entry], path:String, content:String?, create:Bool = false) throws -> [Entry] {
        var result = entries
        guard !path.hasSuffix("/"), ProjectArchive.source(path) else { throw DocumentInput.problem("Недопустимый путь исходника.") }
        if create, let content {
            result.append(Entry(path:path,data:Data(content.utf8),mode:0o100644))
        } else if let i = result.firstIndex(where:{ $0.path == path }) {
            if let content {
                result[i].data = Data(content.utf8)
                result[i].deflate = nil
            } else { result.remove(at:i) }
        } else { throw DocumentInput.problem("Файл отсутствует.") }
        try check(result)
        return result
    }
    struct Delta {
        let added:[String]
        let modified:[String]
        let removed:[String]
        let archive:Data?
    }
    static func delta(_ old:[Entry], _ current:[Entry]) throws -> Delta {
        try check(old)
        try check(current)
        let before = Dictionary(uniqueKeysWithValues:old.map { ($0.path,$0) })
        let keys = Set(current.map(\.path))
        let removed = before.keys.filter { !keys.contains($0) && !$0.hasSuffix("/") }.sorted()
        var edited = current.filter { !$0.path.hasSuffix("/") && (before[$0.path]?.data != $0.data || before[$0.path]?.mode != $0.mode) }
        let added = edited.filter { before[$0.path] == nil }.map(\.path).sorted()
        let modified = edited.filter { before[$0.path] != nil }.map(\.path).sorted()
        if !removed.isEmpty {
            var name = "OMNI-DELETIONS.txt"
            let reserved = Set((Array(before.keys) + Array(keys)).map { $0.lowercased().components(separatedBy:"/")[0] })
            while reserved.contains(name.lowercased()) { name = "_" + name }
            edited.append(Entry(path:name,data:Data(removed.joined(separator:"\n").utf8),mode:0o100644))
        }
        return try Delta(added:added,modified:modified,removed:removed,archive:edited.isEmpty ? nil : zip(edited))
    }
    static func diff(_ old:String, _ new:String) -> String {
        let a = old.components(separatedBy:"\n"), b = new.components(separatedBy:"\n")
        // Cap the worst case of the line difference algorithm for pasted/minified files.
        if a.count+b.count > 4000 || old.utf8.count+new.utf8.count > 300_000 {
            var i = 0
            while i < min(a.count,b.count) && a[i] == b[i] { i += 1 }
            var excerpt = ["Большой файл · первое различие у строки \(i+1)"]
            for line in a.dropFirst(i).prefix(12) { excerpt.append("- " + String(line.prefix(300))) }
            for line in b.dropFirst(i).prefix(12) { excerpt.append("+ " + String(line.prefix(300))) }
            return excerpt.joined(separator:"\n")
        }
        let changes = b.difference(from:a)
        var gone = Set<Int>(), inserted = Set<Int>()
        for change in changes {
            switch change {
            case .remove(let i,_,_): gone.insert(i)
            case .insert(let i,_,_): inserted.insert(i)
            }
        }
        var i = 0, j = 0, out = [String]()
        while i < a.count || j < b.count {
            if gone.contains(i) { out.append("- \(i+1)  " + a[i]); i += 1 }
            else if inserted.contains(j) { out.append("+ \(j+1)  " + b[j]); j += 1 }
            else if i < a.count && j < b.count { out.append("  \(j+1)  " + b[j]); i += 1; j += 1 }
            else { break }
        }
        return out.joined(separator:"\n")
    }
}


struct CodeIntent {
    let query:String
    var revision:CodeRevision?
    var creating = false
    var editing = false
    var exporting = false
    var active:Bool { creating || exporting || revision != nil }
    var zipped:Bool { OmniCode.matches(query,#"\b(?:zip|архив\w*)\b"#) }
    var instruction:String {
        if editing { return ProjectArchive.hint }
        if creating { return OmniCode.instruction }
        return ""
    }
    var listing = false
    var candidates = [String]()
    var selectedGroup: UUID? { revision?.projectID }
    static func heads(_ history:[ChatMessage]) -> [CodeRevision] {
        var latest = [UUID:CodeRevision](), order = [UUID]()
        for rev in history.compactMap(CodeRevision.init) {
            if latest.updateValue(rev,forKey:rev.projectID) == nil { order.append(rev.projectID) }
        }
        return order.compactMap { latest[$0] }
    }
    static func number(_ query:String) -> Int? {
        guard let r = query.range(of:#"(?i)(?:проект(?:а|е|у)?|project)\s*№?\s*[0-9]+"#,options:.regularExpression) else { return nil }
        return Int(query[r].filter(\.isNumber)) ?? 0
    }
    init(query:String, inputs:[ChatAttachment], history:[ChatMessage]) {
        self.query = query
        let hit = OmniCode.matches
        let wants = OmniCode.wantsCode(query)
        let incoming = CodeRevision(ChatMessage(role:.user,content:query,attachments:inputs))
        let reading = OmniCode.readOnly(query)
        let change = hit(query,#"\b(?:исправ\w*|поправ\w*|переделай|добавь|реализуй|обнови|измени|замени|убери|допиши|отредактируй|внеси|почини|перепиши|переименуй|оптимизируй|перекрась|fix|edit|modify|refactor|update|add|patch|change)\b"#) || OmniCode.deletes(query)
        let inspect = hit(query,#"\b(?:объясни|проверь|оцени|изучи|покажи|проанализируй|разбери|посмотри|найди|прочитай|проверка|аудит|анализ|review|explain|check|inspect|read)\b"#)
        let list = hit(query,#"(?i)(список файлов|какие файлы|что (?:внутри |в )(?:zip|архив|проект)|list files)"#)
        let transfer = OmniCode.transfer(query) && (OmniCode.refers(query) || wants || OmniCode.changesOnly(query) || hit(query,#"файлом|в файле|as a file"#))
        let n = Self.number(query)
        let capability = hit(query,#"(?i)что (?:теперь )?(?:тебе )?(?:доступно|умеешь|ты умеешь|ты можешь)|(?:твои|твоих|какие|свои).{0,30}(?:возможност|инструмент)|умеешь ли|можешь ли ты работать|what can you do"#)
        if capability { return }
        if let incoming {
            revision = incoming
        } else if !OmniCode.newProject(query) {
            let last = history.last(where:{ $0.role == .assistant })
            let follow = last.flatMap(CodeRevision.init) != nil && change && (inputs.contains(where: { $0.isImage }) || hit(query,#"строк|ошибк|скриншот|кнопк|цвет|интерфейс|функци|этот|здесь|туда|в н[её]м|в ней|измен[её]нн"#)) && !hit(query,#"напомин|памят|календар|будильник|remind"#) && !OmniScience.requested(query)
            let target = OmniCode.refers(query) || n != nil || hit(query,#"\b(?:игру|программу|код|файл|сайт|скрипт)\b"#)
            if transfer && inputs.isEmpty && n == nil && !zipped && !OmniCode.changesOnly(query),
               last?.content.contains("```") == true, last.flatMap(CodeRevision.init) == nil {
                exporting = true; return
            }
            if transfer || list || follow || (target && (inspect || change)) {
                let heads = Self.heads(history)
                let named = heads.filter { query.localizedCaseInsensitiveContains($0.name) }
                if let n, n > 0, n <= heads.count { revision = heads[n-1] }
                else if n == nil && named.count == 1 { revision = named[0] }
                else if n == nil && heads.count == 1 { revision = heads[0] }
                else if n != nil || !heads.isEmpty {
                    candidates = heads.enumerated().map { "Проект №\($0.offset+1) · \($0.element.name)" }
                    if candidates.isEmpty { candidates = ["Прикрепи исходники к сообщению."] }
                    return
                }
            }
        }
        listing = revision != nil && list && !change
        exporting = revision != nil && transfer && !change && incoming == nil
        editing = revision != nil && !reading && !exporting && !listing && change
        creating = revision == nil && wants && !reading && !OmniScience.requested(query)
    }
    func handles(_ text:String) -> Bool {
        if editing { return true }
        if OmniCode.matches(text,#"(?m)^\s*(?:`{3}|~~~)(?:plot|chart|omni-plot)\s*$"#) { return false }
        return creating || OmniCode.matches(text,#"(?m)^[ \t]*(?:`{3}|~~~)[\w#+.-]*[ \t]+path=\S+"#)
    }
    func deliver(_ reply:String, project:ProjectArchive?) throws -> CodeDelivery? {
        if editing, let project {
            let (bytes,summary) = try project.apply(reply,allowDeletion:OmniCode.deletes(query))
            let updated = try ProjectArchive(bytes:bytes,query:"",limit:64000)
            let one = updated.members.count == 1 && revision?.files.first?.mimeType != "application/zip" && revision?.legacy == nil
            let full = try OmniCode.artifact(updated.members,forceZIP:zipped || !one || OmniCode.changesOnly(query))
            var files = [full]
            if OmniCode.changesOnly(query) {
                files.append(try Self.changes(project,updated))
            }
            return CodeDelivery(summary:summary,files:files)
        }
        guard handles(reply), let output = try OmniCode.parse(reply) else { return nil }
        let file = try OmniCode.artifact(output.entries,forceZIP:zipped)
        return CodeDelivery(summary:output.summary.isEmpty ? "Исходники готовы." : output.summary,files:[file])
    }
    static func changes(_ old:ProjectArchive,_ current:ProjectArchive) throws -> ChatAttachment {
        guard let data = try OmniCode.delta(old.members,current.members).archive else {
            throw DocumentInput.problem("Между версиями нет изменений.")
        }
        return OmniCode.file("Changes.zip",OmniCode.changesType,data)
    }
    func export(history:[ChatMessage]) throws -> CodeDelivery {
        if let revision {
            let project = try revision.load()
            if listing {
                let paths = project.members.filter { !$0.path.hasSuffix("/") }.map(\.path)
                return CodeDelivery(summary:"Файлов · \(paths.count)\n" + paths.prefix(250).joined(separator:"\n") + (paths.count > 250 ? "\nОстальные пути доступны в Omni Code." : ""),files:[])
            }
            if OmniCode.changesOnly(query) {
                guard let prior = history.reversed().lazy.compactMap(CodeRevision.init).first(where:{ $0.projectID == revision.projectID && $0.id != revision.id }) else {
                    throw DocumentInput.problem("Для архива изменений нужны две версии проекта.")
                }
                return try CodeDelivery(summary:"Изменения относительно предыдущей версии.",files:[Self.changes(prior.load(),project)])
            }
            let file = try OmniCode.artifact(project.members,forceZIP:zipped)
            let copy = ChatAttachment(fileName:file.fileName,mimeType:OmniCode.copyType,base64Data:file.base64Data,textContent:nil)
            return CodeDelivery(summary:"Выбранная версия проекта, без новых правок.",files:[copy])
        }
        guard let answer = history.last(where:{ $0.role == .assistant }), let output = try OmniCode.parse(answer.content) else {
            throw DocumentInput.problem("В предыдущем ответе нет готового кода.")
        }
        return try CodeDelivery(summary:"Код из предыдущего ответа.",files:[OmniCode.artifact(output.entries,forceZIP:zipped)])
    }
}
struct CodeDelivery {
    let summary:String
    let files:[ChatAttachment]
}


struct CodeSnapshot {
    let revision:UUID
    let entries:[OmniCode.Entry]
    let previous:[OmniCode.Entry]
    let delta:OmniCode.Delta?
    let previousUnavailable:Bool
    let entryPoint:String?
    let changes:[String:String]
    init(_ current:CodeRevision, prior:CodeRevision?) throws {
        let data = try current.load().members
        let old = try? prior?.load().members
        revision = current.id
        entries = data.filter { !$0.path.hasSuffix("/") }.sorted { $0.path < $1.path }
        previous = old ?? []
        previousUnavailable = prior != nil && old == nil
        delta = try old.map { try OmniCode.delta($0,data) }
        entryPoint = CodeSite.entry(entries)
        var marks = [String:String]()
        for path in delta?.added ?? [] { marks[path] = "+" }
        for path in delta?.modified ?? [] { marks[path] = "±" }
        for path in delta?.removed ?? [] { marks[path] = "−" }
        changes = marks
        all = data
    }
    let all:[OmniCode.Entry]
}

