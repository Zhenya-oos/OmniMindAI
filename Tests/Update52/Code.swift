import Foundation

func testOmniCode() throws {
    let source = "```python path=hello.py\nprint('Привет')\n```"
    let xy = ChatAttachment(fileName:"a.csv",mimeType:"text/plain",base64Data:nil,textContent:"a;w\n0;-1\n2;-1,108")
    precondition(OmniScience.localPlot("Построй график",files:[xy])?.contains("-1.108")==true)
    precondition(OmniScience.localPlot("Пример графика",files:[])?.contains("eps")==true)
    precondition(OmniScience.localPlot("Покажи график",files:[OmniCode.file("a.json",OmniCode.sourceType,Data("[[0,1],[1,2]]".utf8))]) != nil)
    let prompt = CodeIntent(query:"Напиши небольшую игру на Python",inputs:[],history:[])
    precondition(prompt.creating)
    let game = try prompt.deliver(source,project:nil)!
    precondition(game.files.first?.fileName == "hello.py")
    let first = ChatMessage(role:.assistant,content:"Готово",attachments:game.files)
    let edit = CodeIntent(query:"Добавь вторую строку",inputs:[],history:[first])
    precondition(edit.editing)
    let v1 = try edit.revision!.load()
    let response = #"{"summary":"Тест","changes":[{"path":"hello.py","old":"Привет","new":"Женя"}]}"#
    let change = try edit.deliver(response,project:v1)!
    var second = ChatMessage(role:.assistant,content:"2",attachments:change.files)
    second.projectID = first.id
    let v2 = try CodeRevision(second)!.load()
    precondition(v2.page(0).contains("Женя") && v1.page(0).contains("Привет"))
    let prior = [first,second]
    let other = ChatMessage(role:.assistant,content:"other",attachments:first.attachments)
    let projects = [first,other,second]
    let heads = CodeIntent.heads(projects)
    precondition(heads.map(\.id) == [second.id,other.id])
    precondition(CodeIntent(query:"Исправь проект №2",inputs:[],history:projects).revision?.id == other.id)
    precondition(CodeIntent(query:"Исправь проект",inputs:[],history:projects).candidates.count == 2)
    let plain = CodeIntent(query:"Хорошо",inputs:[],history:projects)
    precondition(plain.handles("```html path=index.html\nx\n```"))
    precondition(!plain.handles("```plot\n{}\n```"))
    let req = CodeIntent(query:"Пришли только изменённые файлы",inputs:[],history:prior)
    let delta = try req.export(history:prior)
    precondition(req.exporting && delta.files[0].mimeType == OmniCode.changesType)
    let ready = try ProjectArchive(bytes:delta.files[0].binaryBytes!,query:"",limit:5000)
    precondition(ready.members.count == 1 && ready.page(0).contains("Женя"))
    let previous = [ChatMessage(role:.assistant,content:source)]
    let transfer = CodeIntent(query:"А ты можешь выдать мне код? В файле, а не текстом",inputs:[],history:previous)
    let copy = try transfer.export(history:previous)
    precondition(transfer.exporting && copy.files[0].binaryBytes == game.files[0].binaryBytes)
    let multi = "Сайт\n```html path=index.html\n<script src='src/main.js'></script>\n```\n```js path=src/main.js\nlet x=2\n```"
    let result = try prompt.deliver(multi,project:nil)!
    precondition(result.summary == "Сайт" && result.files[0].mimeType == "application/zip")
    let site = try CodeRevision(ChatMessage(role:.assistant,content:"",attachments:result.files))!.load()
    let web = CodeSite(site.members,"index.html")
    precondition(web.files.count == 2 && web.address?.absoluteString == "omni-local://project/index.html")
    let view = try CodeSnapshot(CodeRevision(second)!,prior:CodeRevision(first))
    precondition(view.changes["hello.py"] == "±")
    let css = OmniCode.Entry(path:"style.css",data:Data("#demo { color:rgb(120, 10, 52); }".utf8),mode:0o100644)
    let js = OmniCode.Entry(path:"src/main.js",data:Data("document.querySelector('#demo').textContent = 'Сработало'".utf8),mode:0o100644)
    let html = OmniCode.Entry(path:"index.html",data:Data("<!doctype html><meta charset=utf-8><link href='style.css' rel='stylesheet'><p id='demo'></p><script src='src/main.js'></script>".utf8),mode:0o100644)
    let app = CodeSite([html,css,js],"index.html")
    let sample = CodeSite([.init(path:"test.js",data:Data("console.log(42)".utf8),mode:0o100644)],"test.js")
    precondition(sample.files.count == 2 && sample.address?.pathExtension == "html")
    precondition(CodeSite.entry([js,html,css]) == "index.html")
    precondition(!CodeSite.canRun("main.swift"))
    if let target = ProcessInfo.processInfo.environment["OMNI_WEB_FIXTURE"] {
        try OmniScience.page(OmniScience.sample).write(toFile:target+"/chart.html",atomically:true,encoding:.utf8)
        let root = URL(fileURLWithPath:target)
        for (i,bundle) in [app,sample].enumerated() {
            let encoded = try JSONEncoder().encode(bundle.files)
            try encoded.write(to:root.appendingPathComponent("site\(i).json"))
            try Data(bundle.address!.absoluteString.utf8).write(to:root.appendingPathComponent("start\(i)"))
        }
        try Data(CodeSite.policy.utf8).write(to:root.appendingPathComponent("policy"))
    }
    let swiftText = String(repeating:"let value = 32\n",count:12_000)
    let input = OmniCode.inputSource(Data(swiftText.utf8),name:"Big.swift")!
    let loose = CodeRevision(ChatMessage(role:.user,content:"",attachments:[input]))!
    let paged = try loose.load(query:"Big.swift",limit:10_000)
    precondition(paged.partial && paged.members[0].data == Data(swiftText.utf8))
    let mixed = CodeRevision(ChatMessage(role:.user,content:"",attachments:result.files + [input]))!
    let merged = try mixed.load()
    precondition(merged.members.count == 3)
    let ordinary = ChatAttachment(fileName:"notes.txt",mimeType:"text/plain",base64Data:nil,textContent:"Планы на день")
    precondition(CodeRevision(ChatMessage(role:.user,content:"",attachments:[ordinary])) == nil)
    precondition(OmniCode.inputSource(Data("текст".utf8),name:"notes.txt") == nil)
    let photo = ChatAttachment(fileName:"a.jpg",mimeType:"image/jpeg",base64Data:"AQID",textContent:nil)
    let follow = CodeIntent(query:"Исправь по скриншоту",inputs:[photo],history:prior)
    precondition(follow.editing && follow.revision?.id == second.id)
    let changeOnly = CodeIntent(query:"Исправь и пришли только изменённые файлы",inputs:[],history:[first])
    let two = try changeOnly.deliver(response,project:v1)!
    precondition(two.files.map(\.mimeType) == ["application/zip",OmniCode.changesType])
    let oldChat = ChatSession(messages:prior)
    let baseURL = URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("revisions.json")
    _ = try ChatHistoryFiles.write([oldChat],at:baseURL)
    let afterRestart = try ChatHistoryFiles.read(Data(contentsOf:baseURL),at:baseURL)
    let reopened = try CodeRevision(afterRestart[0].messages[1])!.load()
    precondition(reopened.page(0).contains("Женя"))
    let template = CodeIntent(query:"Пришли проект архивом",inputs:[],history:prior)
    let exported = try template.export(history:prior)
    precondition(CodeRevision(ChatMessage(role:.assistant,content:"",attachments:exported.files)) == nil)
    let badDelete = #"{"summary":"no","changes":[{"path":"index.html","delete":true},{"path":"a.txt","new":"ok"}]}"#
    precondition((try? site.apply(badDelete)) == nil)
    let deletion = #"{"summary":"done","changes":[{"path":"src/main.js","delete":true}]}"#
    precondition((try? site.apply(deletion)) == nil)
    let less = try site.apply(deletion,allowDeletion:true)
    let revised = try ProjectArchive(bytes:less.0,query:"",limit:4000)
    let diff = try OmniCode.delta(site.members,revised.members)
    precondition(diff.removed == ["src/main.js"] && diff.archive != nil)
    let restored = try OmniCode.replacing(revised.members,path:"src/main.js",content:"let x=2",create:true)
    let same = try OmniCode.delta(site.members,restored)
    precondition(same.archive == nil)
    let snap = OmniCode.diff("a\nb","a\nc")
    precondition(snap.contains("- 2  b") && snap.contains("+ 2  c"))
    precondition((try? OmniCode.parse("```swift\nabc")) == nil)
    precondition((try? OmniCode.parse("```swift path=../bad.swift\nabc\n```")) == nil)
    precondition((try? OmniCode.parse(multi + "\n```js path=SRC/main.js\nx\n```")) == nil)
    precondition(!CodeIntent(query:"Проверь проект без правок",inputs:[],history:prior).editing)
    for q in ["А теперь что доступно?", "Что ты умеешь с архивами?", "Добавь напоминание", "Построй график"] { precondition(CodeIntent(query:q,inputs:[],history:prior).revision == nil) }
    precondition(!CodeIntent(query:"Привет!",inputs:[],history:prior).active)
    precondition(!CodeIntent(query:"Напиши новый проект с нуля",inputs:[],history:prior).editing)
    print("Omni Code · creation, transfer, revisions, delta, delete, isolation, partial input passed")
}
