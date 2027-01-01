import Foundation
@main struct HistoryTests {
    @MainActor static func main() async throws {
        let epoch = UUID()
        let index = OmniHistory()
        let chat = ChatSession(title:"Тесты",messages:[
            ChatMessage(role:.user,content:"Замерил Ternary Bonsai в приложении OmniMind."),
            ChatMessage(role:.assistant,content:"Вижу 0 повторно использованных токенов."),
            ChatMessage(role:.user,content:"Решили проверить кэш. Подготовка контекста заняла 3,57 с.")])
        let secret = ChatSession(messages:[ChatMessage(role:.user,content:"Bonsai пароль abcd")])
        let later = ChatSession(messages:[ChatMessage(role:.user,content:"Выбрали цвет кнопки в студии.")])
        var opts = OmniOptions()
        opts.learn = true
        opts.cloudRecall = true
        let legacy = try JSONDecoder().decode(OmniOptions.self,from:JSONEncoder().encode(opts))
        precondition(legacy.usesHistory && !legacy.permitsHistory(cloud:true))
        opts.cloudHistory = true
        precondition(opts.permitsHistory(cloud:true))
        opts.personal = false
        precondition(!opts.permitsHistory(cloud:true) && !opts.permitsHistory(cloud:false))
        opts.personal = true
        opts.cloudRecall = false
        precondition(!opts.permitsHistory(cloud:true))
        let all = [chat,secret,later]
        let q = "Ну что, продолжим мучить Бонсай?"
        let related = await index.search(all,epoch:epoch,query:q)
        precondition(related.first?.id == chat.id && related[0].synopsis.contains("3,57"), "cross-script retrieval")
        precondition(!related.contains { $0.id == secret.id })
        let latest = await index.search(all,epoch:epoch,query:"На чём мы остановились?")
        precondition(latest.count == 1 && latest.first?.id == later.id)
        let filtered = await index.search(all,epoch:epoch,query:"Bonsai",current:chat.id)
        precondition(!filtered.contains { $0.id == chat.id })
        let greeting = await index.search(all,epoch:epoch,query:"Привет!")
        precondition(greeting.isEmpty)
        let long = ChatSession(messages:[ChatMessage(role:.user,content:String(repeating:"проба ",count:160)+"Дальняя Обсерватория")])
        let end = await index.search([long],epoch:epoch,query:"Обсерватория")
        precondition(end.first?.synopsis.contains("Обсерватория") == true)
        let many = Array(repeating:end[0],count:20)
        precondition(OmniPassage.payload(many,cloud:false).text.count <= 680 && OmniPassage.payload(many,cloud:true).text.count <= 3200)
        opts.excludedChats = [chat.id]
        precondition(opts.eligible(all,temporary:secret.id,deleted:[later.id]).isEmpty)
        var sameID = chat
        sameID.messages[0].content = "Только другой аккаунт"
        let switched = await index.search([sameID],epoch:UUID(),query:"",browse:true)
        precondition(switched.count == 1 && !switched[0].synopsis.contains("Bonsai"))
        var book = OmniNotebook(rows:(0..<250).map { OmniFact(text:"Проект \($0)",kind:.project) })
        let memory = OmniFact(text:"Тест памяти",kind:.plan,automatic:true,sourceChats:[chat.id])
        precondition(book.save(memory) && book.visible.count == 251)
        book.forgetSources([chat.id])
        precondition(book.visible.count == 250 && !OmniNotebook.merge(book.rows,[memory]).contains { !$0.deleted && $0.id == memory.id })
        let local = OmniPassage.payload(related,cloud:false)
        precondition(local.text.contains("3,57") && local.ids.first == chat.id)
        let project = OmniFact(text:"Проект Вега перешёл на прототип",kind:.project,topic:"Вега")
        let plan = OmniFact(text:"Через месяц проверить датчики",kind:.plan,topic:"Вега")
        let result = OmniRecall.ranked([plan,project],query:"Что с прототипом?")
        precondition(result.count == 2 && result.contains(plan))
        let optOut = ChatSession(messages:[ChatMessage(role:.user,content:"Не запоминай, я создал проект Альфа"),ChatMessage(role:.assistant,content:"Расскажи о проекте Альфа")])
        let hidden = await index.search([optOut],epoch:epoch,query:"Альфа")
        precondition(hidden.isEmpty)
        let recited = ChatSession(messages:[ChatMessage(role:.assistant,content:"Проект Альфа",recalledChats:[chat.id])])
        let echoes = await index.search([recited],epoch:epoch,query:"Альфа")
        precondition(echoes.isEmpty)
        let vm = AppViewModel()
        let current = ChatSession()
        vm.sessions = [chat,current]
        vm.agent.options.learn = true
        vm.agent.options.cloudRecall = true
        let blocked = await vm.prepare(q,.cloud,current.id)
        precondition(blocked?.2.isEmpty == true)
        vm.agent.options.cloudHistory = true
        for mode in [AppViewModel.Mode.cloud,.local,.council] {
            let response = await vm.prepare(q,mode,current.id)
            precondition(response?.0.contains("3,57") == true && response?.2 == [chat.id])
        }
        vm.temporaryID = current.id
        let isolated = await vm.prepare(q,.cloud,current.id)
        precondition(isolated?.1.isEmpty == true && isolated?.2.isEmpty == true)
        vm.temporaryID = nil
        _ = vm.agent.book.save(memory)
        vm.includeChat(chat.id,include:false)
        let after = await vm.prepare(q,.local,current.id)
        precondition(after?.2.isEmpty == true && vm.agent.book.visible.isEmpty)
        vm.includeChat(chat.id,include:true)
        vm.deletedChats[chat.id] = Date()
        vm.forgetChat(chat.id)
        let deleted = await vm.prepare(q,.cloud,current.id)
        precondition(deleted?.2.isEmpty == true)
        print("5.1 · history, permissions, isolation, provenance and retention passed")
    }
}
