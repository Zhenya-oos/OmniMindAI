import Foundation

// Scripted responses exercise the real parser and persistence, not a live model's quality.
enum ActionsTest {
    @MainActor static func run(chat:UUID,now:Date,calendar:Calendar) async throws {
        let vm = AppViewModel()
        vm.activeAccountID = UUID()
        vm.openAgentAccount()
        vm.agent.options.learn = true
        vm.agent.options.personal = true
        func start(_ input:String,refs:[OmniFact] = []) -> OmniTurn {
            let uid = UUID()
            vm.sessions = [ChatSession(id:chat,messages:[.init(id:uid)])]
            return OmniTurn(epoch:vm.agentEpoch,chat:chat,user:uid,input:input,cloud:false,
                            options:vm.agent.options,references:refs,previousRequest:vm.agentQuestion?.line)
        }
        func raw(_ actions:[OmniAction],reply:String = "Понял.") -> String {
            let data = try! JSONEncoder().encode(OmniProposal(actions:actions))
            return reply + "\n" + OmniWire.marker + String(decoding:data,as:UTF8.self)
        }
        let sample = "А я вот, кстати, помимо физики, ещё и собственную космическую программу строю. Назвал компанию «Вселенная». Работы, конечно, непочатый край, но мне нравится"
        let trial = start(sample)
        var scratch = vm.agent
        let one = OmniAction(op:"create",quote:"Еще и собственную космическую программу строю",text:"Я строю собственную космическую программу",kind:"project")
        let two = OmniAction(op:"create",quote:"Назвал компанию \"Вселенная\"",text:"Моя компания называется Вселенная",kind:"project",topic:"Вселенная")
        let attempt = trial.apply(raw([one,two]),to:&scratch)
        print("RC probe",scratch.book.visible.count,attempt.warning ?? "OK")
        precondition(scratch.book.visible.count == 2)
        precondition(scratch.book.visible.allSatisfy { $0.sourceChats == [chat] })
        precondition(scratch.book.visible.contains { $0.topic == "Вселенная" })
        var excluded = vm.agent
        excluded.options.excludedChats = [chat]
        _ = trial.apply(raw([one,two]),to:&excluded)
        precondition(excluded.book.visible.isEmpty)
        let before = scratch.book
        let fake = OmniAction(op:"create",quote:"собственную космическую программу закрыл",text:"Я закрыл проект")
        let rejected = trial.apply(raw([fake]),to:&scratch)
        precondition(rejected.warning != nil && scratch.book == before)
        let phrase = "А еще я кстати космическую программу, строю"
        let actual = "А я что-то устал сегодня. Я уже 16 лет бьюсь над загадкой темной энергии. И диплом физика-теоретика, если честно вообще не помогает. Загадка, почему-то до сих пор, не раскрыта. А уже как будто бы и пора"
        let history = OmniAction(op:"create",quote:"Я уже 16 лет бьюсь над загадкой темной энергии",text:"Я изучаю тёмную энергию 16 лет",kind:"interest",importance:0.9)
        let degree = OmniAction(op:"create",quote:"диплом физика-теоретика",text:"У меня диплом физика-теоретика",kind:"person")
        vm.agent.observe(actual,chat:chat)
        precondition(vm.agent.book.visible.isEmpty)
        let empty = try vm.finishAgentReply("Без команды", turn:start(actual))
        precondition(empty == "Без команды" && vm.agent.book.visible.isEmpty)
        let answer = raw([history,degree])
        for i in 1...answer.count {
            let shown = OmniWire.visible(String(answer.prefix(i)),streaming:true)
            precondition("Понял.\n".hasPrefix(shown))
        }
        let clean = try vm.finishAgentReply(answer,turn:start(actual))
        precondition(clean == "Понял." && vm.agent.book.visible.count == 2 && vm.agentToast?.message == "Память обновлена")
        precondition(vm.handleAgentCommand("Запомни, что я люблю кофе",chat:chat))
        let project = OmniAction(op:"create",quote:phrase,text:"Я строю космическую программу",kind:"project")
        _ = try vm.finishAgentReply(raw([project]),turn:start(phrase))
        precondition(vm.agent.book.visible.count == 4 && vm.agentToast?.message == "Память обновлена")
        precondition(OmniRecall.ranked(vm.agent.book.visible,query:"Над чем я работаю?").first?.text == project.text)
        _ = try vm.finishAgentReply(raw([project]),turn:start(phrase))
        precondition(vm.agent.book.visible.count == 4)
        let unique = "По пятницам у нас семейный ритуал — печём хлеб."
        let fact = OmniAction(op:"create",quote:unique,text:"По пятницам мы печём хлеб",kind:"fact",importance:0.8)
        _ = try vm.finishAgentReply(raw([fact]),turn:start(unique))
        let row = vm.agent.book.visible.first(where: { $0.text == fact.text })!
        let new = "Теперь это по средам."
        let update = OmniAction(op:"update",quote:new,text:"По средам мы печём хлеб",kind:"fact",ref:"m1")
        _ = try vm.finishAgentReply(raw([update]),turn:start(new,refs:[row]))
        precondition(vm.agent.book.visible.first(where:{$0.id == row.id})?.text == update.text)
        let follow = await vm.agent.context(for:new,manual:"",cloud:false,editing:true,previous:unique)
        precondition(follow.refs.contains(where:{$0.id == row.id}))
        let saved = vm.agent.book
        _ = try vm.finishAgentReply(raw([update]),turn:start(new,refs:[row]))
        _ = try vm.finishAgentReply(raw([fact]),turn:start("Сегодня праздник"))
        _ = try vm.finishAgentReply(raw([fact]),turn:start("Не сохраняй. " + unique))
        _ = try vm.finishAgentReply(raw([fact]),turn:start("Он сказал «" + unique + "»"))
        _ = try vm.finishAgentReply("Ответ\n[[OMNI]]{",turn:start(phrase))
        precondition(vm.agent.book == saved)
        let manual = saved.visible.first(where:{ !$0.automatic })!
        _ = try vm.finishAgentReply(raw([update]),turn:start(new,refs:[manual]))
        precondition(vm.agent.book == saved)
        let a = OmniFact(text:"По средам у нас выпечка",kind:.fact,automatic:true)
        vm.agent.book.save(a,now:a.changed)
        let b = saved.visible.first(where:{$0.id == row.id})!

        let merge = OmniAction(op:"merge",quote:new,text:update.text,kind:"fact",ref:"m1",duplicate:"m2")
        _ = try vm.finishAgentReply(raw([merge]),turn:start(new,refs:[b,a]))
        precondition(vm.agent.book.visible.count == saved.visible.count && vm.agent.book.rows.contains(where:{$0.id == a.id && $0.deleted}))
        let privateContext = await vm.agent.context(for:"космическая программа",manual:"",cloud:true,editing:true)
        precondition(privateContext.profile.isEmpty && privateContext.refs.isEmpty)
        vm.agent.options.cloudRecall = true
        let shared = await vm.agent.context(for:"космическая программа",manual:"",cloud:true,editing:true)
        precondition(shared.profile.contains("m1 ") && !shared.refs.isEmpty && shared.refs.allSatisfy(\.automatic))
        let unknown = "Клуб открыт у меня по понедельникам"
        let newFact = OmniAction(op:"create",quote:unknown,text:unknown,kind:"fact")
        let disabled = start(unknown)
        vm.agent.options.learn = false
        _ = try vm.finishAgentReply(raw([newFact]),turn:disabled)
        precondition(!vm.agent.book.visible.contains(where:{$0.text == unknown}))
        precondition(start(unknown).tools == .reminders)
        vm.agent.options.learn = true
        let searchNow = "А поищи ты в сети. Может найдёшь такое приложение"
        let bogus = OmniAction(op:"remind",quote:searchNow,text:"Проверить поиск",afterMinutes:12,cadence:"once")
        _ = try vm.finishAgentReply(raw([bogus]),turn:start(searchNow))
        precondition(vm.agent.reminders.isEmpty)
        let request = "Не дай мне забыть через полчаса проверить чайник"
        let act = OmniAction(op:"remind",quote:request,text:"Проверить чайник",afterMinutes:30,cadence:"once")
        let t = start(request)
        precondition(!vm.handleAgentCommand(request,chat:chat))
        let receipt = try vm.finishAgentReply(raw([act]),turn:t)
        precondition(receipt.contains("Только в приложении") && vm.agent.reminders.count == 1 && vm.pendingReminder == nil)
        precondition(vm.agent.reminders[0].next == t.started.addingTimeInterval(1800))
        let undo = vm.agentToast!.undo!
        _ = try vm.finishAgentReply(raw([act]),turn:t)
        precondition(vm.agent.reminders.count == 1)
        vm.undoReminder(undo)
        precondition(vm.agent.reminders.isEmpty)
        let missing = "Напомни завтра покормить Локи"
        precondition(!vm.handleAgentCommand(missing,chat:chat))
        _ = try vm.finishAgentReply(raw([OmniAction(op:"clarify",quote:missing)],reply:"Во сколько?"),turn:start(missing))
        precondition(vm.agentQuestion != nil && vm.agent.reminders.isEmpty)
        let next = start("В десять утра")
        precondition(next.previousRequest == missing)
        let at = OmniAction(op:"remind",quote:next.input,text:"Покормить Локи",at:"2099-01-01T10:00",cadence:"daily")
        _ = try vm.finishAgentReply(raw([at]),turn:next)
        precondition(vm.agentQuestion == nil && vm.agent.reminders.last?.cadence == .daily)
        _ = try vm.finishAgentReply("Во сколько?",turn:start(missing))
        precondition(vm.agentQuestion != nil)
        _ = try vm.finishAgentReply("Ладно",turn:start("В 10:00"))
        precondition(vm.agentQuestion == nil && vm.agent.reminders.count == 2)
        precondition(vm.agent.reminders.last?.title == "покормить Локи")
        let unrelated = "Напомни, что такое горизонт событий?"
        _ = try vm.finishAgentReply(raw([OmniAction(op:"remind",quote:unrelated,text:"Лекция",afterMinutes:10)]),turn:start(unrelated))
        precondition(vm.agent.reminders.count == 2)
        let combined = "Не забудь напомнить через час проверить скорость в токенах. Сколько потребуется на 320 токенов при 16 ток/с?"
        let response = "Около 20 секунд."
        let mix = try vm.finishAgentReply(raw([OmniAction(op:"remind",quote:"через час проверить скорость в токенах",text:"Проверить скорость в токенах",afterMinutes:60)],reply:response),turn:start(combined))
        precondition(mix.hasPrefix(response) && vm.agent.reminders.count == 3)
        let batch = start("Через час проверить скорость в токенах, а ещё через два часа дать Локи корм и в 21:00 включить свет")
        let feed = OmniAction(op:"remind",quote:"через два часа дать Локи корм",text:"Дать Локи корм",afterMinutes:120)
        let light = OmniAction(op:"remind",quote:"в 21:00 включить свет",text:"Включить свет",at:"2099-01-02T21:00")
        let duplicate = OmniAction(op:"remind",quote:"Через час проверить скорость в токенах",text:"Проверить скорость в токенах",afterMinutes:60)
        let grouped = try vm.finishAgentReply(raw([duplicate,feed,feed,light]),turn:batch)
        precondition(vm.agent.reminders.count == 5 && vm.agentToast?.undo?.count == 2 && grouped.contains("Уже запланировано"))
        vm.undoReminder(vm.agentToast!.undo!)
        precondition(vm.agent.reminders.count == 3 && vm.agent.reminders.contains(where:{$0.title == duplicate.text}))
        let clarify = OmniAction(op:"clarify",quote:"в 21:00 включить свет")
        _ = try vm.finishAgentReply(raw([feed,clarify],reply:"В какой день включить свет?"),turn:batch)
        precondition(vm.agentQuestion != nil && vm.agent.reminders.count == 3)
        precondition(vm.handleAgentCommand("Отмена",chat:chat) && vm.agentQuestion == nil)
        let fixed = OmniTurn(epoch:t.epoch,chat:chat,user:t.user,input:request,started:now,cloud:false,options:vm.agent.options,references:[],calendar:calendar)
        var absolute = at
        absolute.at = "2026-12-31T10:00"
        precondition(fixed.due(absolute,now:now) == now.addingTimeInterval(13*3600))
        for bad in ["2026-12-30T10:00","2026-12-32T10:00","2027-02-29T10:00","2027-01-01T25:00"] {
            absolute.at = bad
            precondition(fixed.due(absolute,now:now) == nil)
        }
        let fromDisk = try OmniStore(owner:vm.activeAccountID,directory:vm.testRoot).load()
        precondition(fromDisk == vm.agent)
        vm.openAgentAccount()
        do { _ = try vm.finishAgentReply(raw([at]),turn:next); fatalError("stale epoch") } catch is CancellationError {}
        try wireTests(action:act)
        print("Turn actions: hidden streaming, no trigger writes, update, merge, isolation, consent, calendar, undo and persistence passed")
    }

    static func wireTests(action:OmniAction) throws {
        let payload = try JSONEncoder().encode(OmniProposal(actions:[action],reply:"Ответ"))
        let json = String(decoding:payload,as:UTF8.self)
        let fence = "\u{60}\u{60}\u{60}"
        for ordinary in [json, #"{"reply":"ok"}"#, "Код\n" + fence + "json\n" + json + "\n" + fence,
                        fence + "\n[[OMNI]]" + json + "\n" + fence, "Пример [[OMNI]] в строке"] {
            precondition(OmniWire.visible(ordinary,streaming:true) == ordinary)
            precondition(OmniWire.unpack(ordinary).1 == nil && OmniWire.unpack(ordinary).0 == ordinary)
        }
        let annotated = OmniWire.addingNotice("\n⚠️ Вложение сокращено",to:"Ответ\n[[OMNI]]" + json)
        precondition(OmniWire.unpack(annotated).1?.actions == [action] && OmniWire.unpack(annotated).0 == "Ответ\n⚠️ Вложение сокращено")
        var calls = OmniCalls()
        for (i,c) in json.enumerated() {
            var f = ["arguments":String(c)]
            if i == 0 { f["name"] = "omni_actions" }
            let entry: [String:Any] = ["index":0,"function":f]
            calls.ingest(["choices":[["delta":["tool_calls":[entry]]]]])
        }
        let raw = calls.finish("",complete:true)
        precondition(OmniWire.unpack(raw).1?.actions == [action])
        precondition(OmniWire.unpack(raw).0 == "Ответ")
        precondition(OmniWire.unpack(calls.finish("",complete:false)).1 == nil)
        var google = OmniCalls()
        let fn: [String:Any] = ["name":OmniTools.name,"args":try JSONSerialization.jsonObject(with:payload)]
        google.google(["candidates":[["content":["parts":[["functionCall":fn]]]]]])
        precondition(OmniWire.unpack(google.finish("",complete:true)).1?.actions == [action])
        precondition(JSONSerialization.isValidJSONObject(OmniTools.all.chatTool))
        precondition(JSONSerialization.isValidJSONObject(OmniTools.reminders.declaration))
        precondition(OmniWire.visible("код: [1,2]",streaming:false) == "код: [1,2]")
    }
}
