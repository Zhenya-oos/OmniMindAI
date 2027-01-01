import Foundation
@main struct Tests {
    @MainActor static func main() async throws {
        precondition(GenerationLimit.check(Array(repeating:1,count:31),elapsed:1) == nil)
        precondition(GenerationLimit.check(Array(repeating:1,count:32),elapsed:1) == .repetition)
        precondition(GenerationLimit.check(Array(repeating:[1,2,3],count:15).flatMap { $0 },elapsed:2) == .repetition)
        precondition(GenerationLimit.check(Array(1...500),elapsed:42) == nil)
        precondition(GenerationLimit.check(Array(1...1536),elapsed:1) == .length)
        precondition(GenerationLimit.check([1,2],elapsed:181) == .time)
        let model = "Ternary-Bonsai-2-9B-"
        precondition(GGUFFilePolicy.unsupportedReason(model+"Q2_0.gguf") == nil)
        precondition(GGUFFilePolicy.quant(model+"PQ2_0.gguf") == "PQ2_0")
        precondition(GGUFFilePolicy.quant(model+"PTQ1_0.gguf") == "PTQ1_0")
        for n in ["PQ2_0","PTQ1_0","PQ2_0-MTP-Q8_0","DFlash2-Q8_0"] {
            precondition(GGUFFilePolicy.unsupportedReason(model+n+".gguf") != nil)
        }
        let office = DocumentExportService.shared
        precondition(!DocumentExportService.hasExportContent("PDF-файл создан из ответа №2."))
        let solve = ChatMessage(role: .assistant, content: "# Разбор задачи\n\nРешение $w(a)=-1$ и $x_1=42$.\n\n| x | y |\n|---|---|\n| 1 | 2 |\n\nИтог_789")
        let code = ChatMessage(role: .assistant, content: "С кодингом у меня всё довольно бодро")
        let doc = try office.export(markdown: code.content, format: .docx)
        let ack = ChatMessage(role: .assistant, content: "Документ Word (.docx) создан из предыдущего ответа.", generatedDocuments: [doc])
        let history = [ChatMessage(role:.user,content:"Реши задачу"), solve, ChatMessage(role:.assistant,content:"⚠️ Ошибка"), code, ack]
        let answers = history.filter(AnswerExport.canExport)
        precondition(answers == [solve,code])
        func format(_ text:String, _ h:[ChatMessage]) -> ExportFileFormat? {
            AnswerExport.format(for:text,explicit:DocumentExportService.detectRequestedFormat(in:text),history:h)
        }
        let follow = "А теперь так же с разбором задачи"
        precondition(format(follow,history) == .docx)
        precondition(format(follow,[solve,code]) == nil)
        precondition(format("Переноси",history + [ChatMessage(role:.user,content:follow),ChatMessage(role:.assistant,content:"Да, перенесу в Word полный разбор")]) == .docx)
        precondition(format("Переноси",[code]) == nil)
        precondition(DocumentExportService.detectRequestedFormat(in:"save my password") == nil)
        precondition(format("Перенеси свой последний ответ в ворд",history) == .docx)
        precondition(format("Сохрани второй ответ в Excel",history) == .xlsx)
        precondition(format("Экспортируй предпоследний ответ в PowerPoint",history) == .pptx)
        precondition(format("Перенеси ответ №1 в PDF",history) == .pdf)
        precondition(format("Не переноси ответ в Word",history) == nil)
        precondition(DocumentExportService.detectRequestedFormat(in:"Как перенести ответ в Word?") == nil)
        precondition(format("Сделай новый отчёт в Word о кометах",history) == nil)
        precondition(format("А теперь так же с изображением",history) == nil)
        func test(_ s:String,_ want:AnswerExport.Match) { precondition(AnswerExport.match(s,answers:answers) == want,s) }
        test("перенеси ответ сюда",.choose)
        test(follow,.exact(0))
        test("Перенеси свой последний ответ в ворд",.exact(1))
        test("Перенеси первый ответ в ворд",.exact(0))
        test("Сохрани второй ответ в Excel",.exact(1))
        test("Перенеси ответ №1 в PDF",.exact(0))
        test("Перенеси 2-й ответ с конца в PDF",.exact(0))
        test("Сохрани ответ с цитатой «КОДИНГОМ» в PDF",.exact(1))
        test("Перенеси предпоследний ответ в PDF",.exact(0))
        test("Перенеси десятый ответ в ворд",.missing)
        test("Сохрани ответ #0 в Word",.missing)
        test("Сохрани ответ про кометы в Word",.choose)
        test("Переноси",.choose)
        precondition(AnswerExport.match(follow,answers:[solve,solve,code]) == .choose)
        precondition(AnswerExport.match(follow,answers:[]) == .missing)
        precondition(AnswerExport.match("Перенеси первый ответ в ворд",answers:[solve] + Array(repeating:code,count:50)) == .exact(0))
        precondition(!AnswerExport.canExport(ChatMessage(role:.assistant,content:"Документ Word (.docx) создан из ответа №1.")))
        for f in [ExportFileFormat.docx,.xlsx,.pptx] {
            let item = try office.export(markdown: solve.content,format:f)
            precondition(item.sizeBytes > 0)
            try FileManager.default.moveItem(at:item.fileURL,to:item.fileURL.deletingLastPathComponent().appendingPathComponent("test."+f.fileExtension))
        }
        let deck = try office.export(markdown: #"""
        # Динамическая тёмная энергия
        ## Расширение Вселенной
        - Ускоренное расширение означает $q_0 < 0$.
        - Космологическая постоянная $\Lambda$ соответствует $w = -1$.
        - Для динамической энергии $w(z)$ может меняться со временем.
        - Обозначение $\rho_\Lambda$ описывает плотность энергии вакуума.
        ## Квинтэссенция
        - Скалярное поле $\phi$ и его потенциал $V(\phi)$.
        - Эффективный параметр $w_{\text{eff}} \neq -1$.
        ## Обозначения
        | Символ | Смысл |
        | --- | --- |
        | $\phi$ | Скалярное поле |
        | $V(\phi)$ | Потенциал поля |
        """#,format:.pptx)
        try FileManager.default.moveItem(at:deck.fileURL,to:deck.fileURL.deletingLastPathComponent().appendingPathComponent("science.pptx"))
        let vm = Harness()
        vm.sessions = [ChatSession(title:"Основной чат", messages:[solve,code]),
                       ChatSession(title:"Другой чат", messages:[code])]
        vm.currentSessionID = vm.sessions[0].id
        await vm.send("Перенеси свой последний ответ в ворд")
        precondition(vm.currentMessages.last?.generatedDocuments?.first?.displayTitle.contains("кодингом") == true)
        await vm.send(follow)
        precondition(vm.currentMessages.last?.generatedDocuments?.first?.displayTitle == "Разбор задачи")
        for command in ["И если можно то и в пдф","А теперь в PDF","И этот тоже"] {
            let recent = vm.currentMessages.last
            precondition(format(command, vm.currentMessages) == (command == "И этот тоже" ? .docx : .pdf))
            precondition(AnswerExport.match(command,answers:answers,recent:recent) == .exact(0))
        }
        await vm.send("Перенеси первый ответ в Excel")
        precondition(vm.currentMessages.last?.generatedDocuments?.first?.format == .xlsx)
        await vm.send("Перенеси ответ №20 в ворд")
        precondition(vm.currentMessages.last?.content.hasPrefix("⚠️") == true)
        await vm.send("Перенеси ответ про космологию в ворд")
        guard let request = vm.pendingAnswerExport else { fatalError("missing chooser") }
        precondition(request.candidates == [solve.id,code.id])
        await vm.selectAnswerForExport(request,messageID:solve.id)
        precondition(vm.currentMessages.last?.generatedDocuments?.first?.displayTitle == "Разбор задачи")
        precondition(vm.sessions[1].messages == [code])
        await vm.send("Сохрани ответ про задачу с примерами в ворд")
        if let stale = vm.pendingAnswerExport {
            vm.currentSessionID = vm.sessions[1].id
            await vm.selectAnswerForExport(stale,messageID:code.id)
            precondition(vm.currentMessages == [code])
        }
        print("RC5: export and dialog checks passed")
    }
}
