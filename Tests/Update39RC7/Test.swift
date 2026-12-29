import Foundation
@main struct Regression {
    @MainActor static func main() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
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
        vm.streamingSessionID = second.id
        vm.deleteChat(second)
        vm.drain()
        precondition(vm.cancelled && vm.currentSessionID == first.id && vm.inputText == "Черновик")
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
