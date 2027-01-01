import Foundation
@main struct Regression {
    @MainActor static func main() async throws {
        try testOmniCode()
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let catalog = try ReleaseCatalog.fromServer(Data(#"[{"configuration":{"revision":2,"labels":{"m":"Model"},"priceNotes":{},"showPriceNotes":false,"galleryPreviewSize":66}}]"#.utf8))
        let testDefaults = UserDefaults(suiteName:UUID().uuidString)!
        catalog.save("test",defaults:testDefaults)
        precondition(ReleaseCatalog.load("test",defaults:testDefaults) == catalog)
        testDefaults.set(Data([0]),forKey:"test")
        precondition(ReleaseCatalog.load("test",defaults:testDefaults) == .builtIn)
        let perf = LocalPerformance(start:ProcessInfo.processInfo.systemUptime-11)
        let referenceTime = ProcessInfo.processInfo.systemUptime
        perf.output(at:referenceTime-7)
        perf.output(at:referenceTime-2)
        perf.textTokens(31,elapsed:2,input:100,cached:40,prefill:1,load:0)
        let summary = perf.summary().replacingOccurrences(of:",",with:".")
        precondition(summary.contains("4.00 с") && summary.contains("15.0 ток./с") && summary.contains("использовано 40"),summary)
        let engine = TestEngine()
        precondition(engine.prepareContext(for:"ABCDE"))
        precondition(engine.prepareContext(for:"ABCDXY") && engine.generationStats.reused == 4 && engine.tokensRead == 7)
        engine.canRewind = false
        precondition(engine.prepareContext(for:"ABCDZZ") && engine.generationStats.reused == 0)
        engine.failDecode = true
        precondition(!engine.prepareContext(for:"ABCDZZ123"))
        engine.failDecode = false
        precondition(engine.prepareContext(for:"ABCDZZ123") && engine.generationStats.reused == 0)
        if let location = ProcessInfo.processInfo.environment["OMNI_ZIP_FIXTURE"] {
            let bytes = try Data(contentsOf:URL(fileURLWithPath:location))
            let actual = try ProjectArchive(bytes:bytes,query:"Измени project.yml",limit:120000)
            precondition(actual.context.contains("MARKETING_VERSION") && actual.partial)
            var calls = 0
            let all = try await actual.review(full:true,query:"review",editing:false) { text,_ in
                if calls < actual.pageCount {
                    precondition(text.contains(actual.page(calls)) && actual.page(calls).utf8.count <= actual.pageLimit)
                    precondition(!actual.page(calls).contains("\u{fffd}"))
                }
                calls += 1
                return "note"
            }
            precondition(calls == actual.pageCount+1 && all.2.contains("\(actual.sourceCount) из \(actual.sourceCount)"))
            let target = actual.paths(actual.pageCount-1).last!
            let wanted = actual.search(target,excluding:[0])!
            calls = 0
            var inFinal = false
            let guided = try await actual.review(full:false,query:"check",editing:false,beginSynthesis:{ inFinal = true }) { text,_ in
                calls += 1
                precondition(inFinal == (calls == 3))
                if calls == 1 { return "one\n{\"search\":\"\(target)\"}" }
                if calls == 2 { precondition(text.contains(actual.page(wanted))); return "two" }
                precondition(text.contains("one") && text.contains("two"))
                return "ok"
            }
            precondition(calls == 3 && guided.1 == "ok")
            print("ZIP",actual.sourceCount,actual.omitted,actual.pageCount)
            let instruction = #"{"summary":"Тест","changes":[{"path":"project.yml","old":"name: OmniMindAI","new":"name: TestProject"}]}"#
            let (changed,_) = try actual.apply(instruction)
            let reread = try ProjectArchive(bytes:changed,query:"project.yml",limit:120000)
            precondition(reread.context.contains("name: TestProject"))
            try changed.write(to:URL(fileURLWithPath:location+".roundtrip"))
            print("4.0: exported real source tree and read it again")
        }
        let sourceZIP = try Data(contentsOf: root.appendingPathComponent("source.zip"))
        let archive = try ProjectArchive(bytes: sourceZIP, query: "Исправь main.swift", limit: 9000)
        precondition(archive.context.contains("let value = 1") && !archive.context.contains("hidden"))
        let plan = #"{"summary":"OK","changes":[{"path":"Проект/main.swift","old":"value = 1","new":"value = 2"},{"path":"Проект/new.swift","new":"let result = value"}]}"#
        let (output,_) = try archive.apply(plan)
        try output.write(to: root.appendingPathComponent("edited.zip"))
        precondition((try? archive.apply(plan.replacingOccurrences(of:"new.swift",with:"../new.swift"))) == nil)
        precondition((try? archive.apply(plan.replacingOccurrences(of:"value = 1",with:"missing"))) == nil)
        precondition((try? archive.apply(String(plan.dropLast()))) == nil)
        precondition(ProjectArchive.wantsEdits("Поправь код и пришли ZIP"))
        precondition(!ProjectArchive.wantsEdits("Только проверь проект, не меняй код"))
        for path in ["../bad.swift","/outside.txt","a/../b.txt","C:/data.txt"] {
            let unsafe = MinimalZipWriter.buildArchive(entries:[(path,Data([1]))])
            precondition((try? ProjectArchive(bytes:unsafe,query:"",limit:9000)) == nil)
        }
        for q in ["Теперь его массу посчитай", "Добавь пример", "Добавь ссылку на источник"] {
            precondition(!ChatToolPolicy.isImageEdit(q,hasReference:true))
            precondition(ChatMediaCommand.contextualVariation(q,previous:"Сатурн") == nil)
            precondition(!ChatMediaCommand.shouldClassify(q,previous:"Сатурн"))
        }
        precondition(ChatToolPolicy.isImageEdit("Добавь Луну на эту картинку",hasReference:true))
        for q in ["четвёртое фото","четвертое фото","картинка №4","4-е фото"] {
            precondition(ChatToolPolicy.referenceIndex(q,count:6) == 3)
        }
        precondition(ChatToolPolicy.referenceIndex("фото №7",count:6) == nil)
        for q in ["Без поиска, какая сегодня погода?", "Не надо искать в интернете, что сегодня за день?", "Погоди, я ещё думаю", "Без интернета найди сайт Apple"] {
            precondition(!SearchIntentPolicy.needsSearch(q))
        }
        precondition(SearchIntentPolicy.needsSearch("Найди сайт Apple"))
        for q in ["Что в этом PDF-файле?", "Проанализируй документ Word", "Проверь этот файл Excel на ошибки", "Хочу обсудить презентацию"] {
            precondition(DocumentExportService.detectRequestedFormat(in:q) == nil)
        }
        precondition(DocumentExportService.detectRequestedFormat(in:"Сделай PDF из текста") == .pdf)
        let content = "# Общий заголовок\n\n## Первый раздел\n\nКод `x**2` и `__init__`."
        for format in [ExportFileFormat.docx,.xlsx,.pptx] {
            let item = try DocumentExportService.shared.export(markdown:content,format:format)
            let data = try Data(contentsOf:item.fileURL)
            let body = try DocumentInput.text(data,ext:format.fileExtension)
            precondition(body.contains("x**2") && body.contains("__init__"),body)
            precondition(body.contains("Общий заголовок") && body.contains("Первый раздел"),body)
        }
        func sample(_ ext:String) throws -> String {
            try DocumentInput.text(Data(contentsOf: root.appendingPathComponent("sample."+ext)),ext:ext)
        }
        let doc = try sample("docx"), slides = try sample("pptx"), cells = try sample("xlsx")
        precondition(doc.contains("Начало & конец"))
        precondition(slides.contains("Слайд 2") && slides.contains("Слайд 10"))
        precondition(slides.range(of:"Слайд 2")!.lowerBound < slides.range(of:"Слайд 10")!.lowerBound)
        precondition(cells.contains("Измерение") && cells.contains("42"))
        precondition((try? DocumentInput.text(Data([1,2]),ext:"docx")) == nil)
        precondition((try? DocumentInput.checked(String(repeating:"я", count:120001))) == nil)
        let docContext = LocalTurnPolicy.fileContext(["Верх"+String(repeating:"а", count:8000)+"Конец"],budget:3000)
        precondition(docContext.partial && docContext.text.count == 3000 && docContext.text.hasPrefix("Верх") && docContext.text.hasSuffix("Конец"))
        precondition(LocalTurnPolicy.usesPreviousImage("А где он сидит?",recentUserTurns:1))
        precondition(LocalTurnPolicy.usesPreviousImage("Опиши его уши",recentUserTurns:1))
        precondition(!LocalTurnPolicy.usesPreviousImage("Почему небо голубого цвета?",recentUserTurns:1))
        precondition(!LocalTurnPolicy.usesPreviousImage("Что такое цветовой заряд?",recentUserTurns:1))
        let opening = LocalOpening(continuing:true,request:"Что думаешь о тёмной энергии?")
        precondition(opening.display("Прив",streaming:true).isEmpty)
        precondition(opening.display("Привет, Женя!\nОтвет") == "Ответ")
        precondition(LocalOpening(continuing:true,request:"Напиши письмо").display("Привет! Текст") == "Привет! Текст")
        precondition(!GGUFFilePolicy.isTextCandidate("Bonsai-9B-MTP-Q2_0.gguf"))
        let source = "Стабильная **iOS 27.3.1**. Она вышла **21 декабря** для **iPhone 11** и новее."
        let clean = MarkdownTextPolicy.normalizeInlineMarkup(source)
        precondition(clean == source, clean)
        let range = "x ∈ [1, 2] и текст [3]"
        precondition(CitationMarkup.indices(range) == [3])
        precondition(CitationMarkup.historicalText(range).contains("[1, 2]"))
        precondition(CitationMarkup.link(range,sources:[(1,"https://a.com"),(3,"https://c.com")]).contains("[1, 2]"))
        precondition(MathMarkup.split("Цена $5 и $10").count == 1)
        precondition(MathMarkup.split("$w=-1$ , далее") == [.formula("w=-1",display:false),.text(", далее")])
        precondition(MarkdownTextPolicy.prepareMessage("- 5 кг").hasPrefix("- 5"))
        let text = String(repeating:"Текст. 🐈 Продолжаем чтение!\n",count:240) + "Конец."
        let chunks = SpeechChunks.split(text)
        precondition(chunks.count > 2 && chunks.allSatisfy{ !$0.isEmpty && $0.count <= 650 } && chunks.joined() == text)
        var buffer = LiveTranscriptBuffer()
        @discardableResult func send(_ input:String="",_ output:String="",end:Bool=false,cut:Bool=false) -> (String,String)? {
            buffer.accept(input:input,output:output,ended:end,interrupted:cut,now:1)
        }
        send("Вопрос")
        precondition(send(end:true) == nil)
        send("","От")
        send("","вет")
        let pair = send(end:true)
        precondition(pair?.0 == "Вопрос" && pair?.1 == "Ответ")
        precondition(send(end:true) == nil && buffer.commit() == nil)
        send("","Два",end:true)
        send("Второй")
        precondition(buffer.commit()?.0 == "Второй")
        send("Оборвано")
        send(cut:true)
        precondition(send("Новый","Три",end:true)?.0 == "Новый")
        let store = MediaHistoryStore(root:root,owner:nil)
        let saved = try store.add(model:"A",image:Data([1]))
        try store.toggle(saved.id)
        precondition(store.load().first?.favorite == true)
        try store.toggle(saved.id)
        precondition(store.load().first?.favorite == false)
        precondition(!SearchIntentPolicy.needsSearch("Я твой разработчик, меня зовут Евгений, я тестирую API сейчас"))
        precondition(ChatMediaCommand.imagePrompt("Создай научную визуализацию Солнечной системы в 16:9") != nil)
        let index = store.root.appendingPathComponent("index.json")
        try Data("broken".utf8).write(to:index)
        precondition(store.load().first?.id == saved.id)
        _ = try store.add(model:"B",image:Data([2]))
        let files = try FileManager.default.contentsOfDirectory(atPath:store.root.path)
        precondition(store.load().count == 2 && files.contains{ $0.contains(".backup-") })
        precondition(!DocumentExportService.hasExportContent("Готово! Файл «тест» создан."))
        precondition(!DocumentExportService.hasExportContent("⚠️ Для этой модели не выбран проектор."))
        precondition(DocumentExportService.hasExportContent("Вот данные\n\nx = 17"))
        let vm = SessionTest()
        vm.loadSessions()
        vm.drain()
        let first = vm.sessions[0]
        vm.inputText = "Черновик"
        vm.pendingAttachments = [ChatAttachment(fileName:"a",mimeType:"text/plain",base64Data:nil,textContent:"данные")]
        vm.createNewChat()
        precondition(vm.inputText.isEmpty && vm.pendingAttachments.isEmpty)
        let second = vm.sessions[0]
        vm.inputText = "Второй"
        let ask = Task { await vm.ask() }
        while vm.imageRequestSummary == nil { await Task.yield() }
        vm.selectChat(first)
        let approved = await ask.value
        precondition(!approved && vm.imageRequestSummary == nil)
        precondition(vm.inputText == "Черновик" && vm.pendingAttachments.count == 1)
        vm.selectChat(second)
        precondition(vm.inputText == "Второй" && vm.pendingAttachments.isEmpty)
        vm.drain()
        // A persisted deletion wins even if the device stopped before rewriting history.
        let stale = SessionTest()
        stale.deletedChats[second.id] = Date()
        stale.loadSessions()
        precondition(stale.sessions.count == 1 && stale.currentSessionID == first.id)
        vm.streamingSessionID = second.id
        vm.deleteChat(second)
        vm.drain()
        precondition(vm.cancelled && vm.currentSessionID == first.id && vm.inputText == "Черновик")
        vm.streamingSessionID = nil
        vm.createTemporaryChat()
        let temporary = vm.currentSessionID
        precondition(vm.isTemporary && vm.persistentSessions.count == 1)
        vm.sessions[0].messages = [ChatMessage(role:.user,content:"private session")]
        vm.inputText = "private draft"
        vm.saveSessions()
        vm.drain()
        let persisted = try JSONDecoder().decode([ChatSession].self,from:Data(contentsOf:vm.sessionsFileURL))
        precondition(!persisted.contains { $0.id == temporary })
        vm.selectChat(first)
        precondition(!vm.isTemporary && !vm.sessions.contains { $0.id == temporary } && vm.inputText == "Черновик")
        let sourceBytes = Data(#"{"id":"src_12","title":"A","url":"https://example.test","content":"snippet"}"#.utf8)
        let srcA = try JSONDecoder().decode(SearchSource.self,from:sourceBytes)
        let srcB = try JSONDecoder().decode(SearchSource.self,from:sourceBytes)
        precondition(srcA.id == srcB.id)
        let iso = Data(#"{"title":"Test","updatedAt":"2026-01-01T00:00:00.000Z","messages":[]}"#.utf8)
        let isoChat = try JSONDecoder().decode(ChatSession.self,from:iso)
        precondition(isoChat.updatedAt.timeIntervalSince1970 == 1767225600)
        let brokenDate = Data(#"{"title":"Test","updatedAt":"broken","messages":[]}"#.utf8)
        precondition((try? JSONDecoder().decode(ChatSession.self,from:brokenDate)) == nil)
        let blob = Data(repeating:123,count:1_048_576)
        let file = ChatAttachment(fileName:"photo.png",mimeType:"image/png",base64Data:blob.base64EncodedString(),textContent:nil)
        let old = [ChatSession(messages:[ChatMessage(role:.user,content:"Фото",attachments:[file])])]
        let legacy = try JSONEncoder().encode(old)
        try legacy.write(to:vm.sessionsFileURL,options:.atomic)
        let upgraded = SessionTest()
        upgraded.loadSessions()
        upgraded.drain()
        let newBytes = try Data(contentsOf:vm.sessionsFileURL)
        precondition(newBytes.count < 4096 && !String(decoding:newBytes,as:UTF8.self).contains("base64Data"))
        let loaded = try ChatHistoryFiles.read(newBytes,at:vm.sessionsFileURL)
        let media = loaded[0].messages[0].attachments![0]
        precondition(!media.hasInlineData && media.binaryBytes == blob)
        precondition((try? JSONDecoder().decode([ChatSession].self,from:newBytes)) == nil)
        let portable = try JSONEncoder().encode(loaded)
        let restored = try JSONDecoder().decode([ChatSession].self,from:portable)
        precondition(restored == old)
        let invalid = ChatAttachment(fileName:"bad",mimeType:"image/png",base64Data:"?",textContent:nil)
        let badHistory = [ChatSession(messages:[ChatMessage(role:.user,content:"bad",attachments:[invalid])])]
        precondition((try? ChatHistoryFiles.write(badHistory,at:vm.sessionsFileURL)) == nil)
        let intact = try Data(contentsOf:vm.sessionsFileURL)
        precondition(intact == newBytes)
        let damaged = Data(#"[{"messages":[{"role":"invalid","content":4}]}]"#.utf8)
        try damaged.write(to:vm.sessionsFileURL)
        let repaired = SessionTest()
        repaired.loadSessions()
        precondition(repaired.chatAlertMessage != nil)
        repaired.sessions[0].messages = [ChatMessage(role:.user,content:"после сбоя")]
        repaired.saveSessions()
        repaired.drain()
        let original = try Data(contentsOf:vm.sessionsFileURL)
        precondition(original == damaged)
        let nextLaunch = SessionTest()
        nextLaunch.loadSessions()
        precondition(nextLaunch.sessions[0].messages.first?.content == "после сбоя")
        print("RC7 regression tests passed")
    }
}
