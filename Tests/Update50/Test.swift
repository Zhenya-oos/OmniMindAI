import Foundation

@main
struct Update50 {
    @MainActor static func main() async throws {
        let chat = UUID(), owner = UUID()
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 21))!
        let later = now.addingTimeInterval(3600)

        var sample = OmniState()
        sample.options.learn = true
        let actual = "А я что-то устал сегодня. Я уже 16 лет бьюсь над загадкой темной энергии. И диплом физика-теоретика, если честно вообще не помогает. Загадка, почему-то до сих пор, не раскрыта. А уже как будто бы и пора"
        sample.observe(actual,chat:chat,now:now)
        print(sample.book.visible.map { $0.text })
        precondition(sample.book.visible.count == 2 && sample.book.visible.contains { $0.text.contains("16 лет") } && sample.book.visible.contains { $0.text == "У меня диплом физика-теоретика" })
        sample.observe(actual,chat:chat,now:later)
        precondition(sample.book.visible.count == 2)
        precondition(OmniCapture.fragments("Кстати, меня зовут Женя, я живу в Москве и люблю чай.",explicit:false).count == 3)
        precondition(OmniCapture.fragments("Запомни, что я люблю чай. Моего кота зовут Локи",explicit:true).count == 2)
        precondition(OmniCapture.fragments("Я работаю над книгой. Не запоминай это",explicit:false).isEmpty)
        precondition(OmniCapture.verifiedQuotes(#"["Я пишу статьи","Я люблю футбол"]"#,source:"Я пишу статьи").count == 1)
        func parse(_ s:String) -> OmniReminder? { OmniTime.parse(s,chat:chat,now:now,calendar:calendar) }
        precondition(parse("Напомни через полчаса полить цветы")?.next == now.addingTimeInterval(1800))
        precondition(parse("Напомни мне завтра в 10:00 проверить кэш")?.next == now.addingTimeInterval(13*3600))
        precondition(parse("Напомни покормить Локи завтра в 7 вечера")?.title == "покормить Локи")
        precondition(parse("Напомни покормить Локи завтра в 7 вечера")?.next == now.addingTimeInterval(22*3600))
        precondition(parse("Напомни каждый день в 9:15 открыть почту")?.cadence == .daily)
        precondition(parse("Напомни 31.12.2026 в 10:00 проверить кэш")?.next == now.addingTimeInterval(13*3600))
        precondition(parse("Напомни сегодня в 10:00 выйти") == nil)
        precondition(parse("Напомни завтра проверить кэш") == nil)
        precondition(parse("Напомни в 25:71 выйти") == nil)
        precondition(parse("Напомни в пятницу в 12:00 позвонить")?.next == now.addingTimeInterval(39*3600))
        precondition(parse("Напомни через пять минут выйти")?.next == now.addingTimeInterval(300))
        precondition(parse("Напомни через 1 час 30 минут позвонить")?.next == now.addingTimeInterval(5400))
        precondition(parse("Напомни 1 января в десять утра проверить кэш")?.next == now.addingTimeInterval(37*3600))
        var state = OmniState()
        precondition(!state.options.sync && !state.options.proactive && !state.options.cloudRecall && !state.options.automatic)
        state.options.name = "Такт младший😀"
        precondition(state.options.identity.contains("Такт младший😀"))
        let addressed = state.options.command("Такт младший😀, запомни, что я люблю чай")
        precondition(OmniState.explicitNote(addressed) && OmniCapture.detect(addressed, auto: false)?.text == "я люблю чай")
        precondition(state.options.command("Такт младший😀ка") == "Такт младший😀ка")
        let cat = "Моего кота зовут Локи"
        state.observe(cat, chat:chat, now:now)
        precondition(state.book.rows.isEmpty)
        state.options.learn = true
        for input in ["Я люблю котов?", "Мой пароль 513695", "Я изучаю API_KEY", "Забудь мой адрес", "Мой проект https://example.com", "Я люблю чай\nМой проект 1", "Мне интересны 1234567890", "Я работаю над этим, не запоминай"] {
            state.observe(input,chat:chat,now:now)
        }
        precondition(state.book.rows.isEmpty)
        precondition(OmniState.explicitNote("Омни, запомни, что я люблю кофе"))
        precondition(OmniCapture.detect("Запомни, что я люблю кофе",auto:false)?.text == "я люблю кофе")
        precondition(OmniCapture.detect("Я изучаю физику",auto:false) == nil)
        for input in [cat,cat,"Меня зовут Женя","Я живу в Риме","Теперь я живу в Москве","Мне интересна космология","Предпочитаю короткие ответы"] {
            state.observe(input,chat:chat,now:now)
        }
        precondition(state.book.visible.count == 5 && !state.book.visible.contains { $0.text.contains("Риме") })
        let rows = state.book.rows
        let hit = OmniRecall.ranked(rows,query:"Расскажи о питомце",now:now)
        precondition(hit.first?.text == cat)
        let deep = OmniRecall.ranked(rows,query:"Предмет",now:now,semantic: { $0 == cat ? 0.9 : 0 })
        precondition(deep.first?.text == cat)
        let plan = OmniFact(text:"Поездка",kind:.plan,changed:now)
        precondition(OmniRecall.ranked([plan],query:"Поездка",now:now.addingTimeInterval(40*86400)).isEmpty)
        precondition(OmniRecall.ranked([plan],query:"Поездка",now:now.addingTimeInterval(40*86400),browsing:true).count == 1)
        let profile = await state.profile(for:"Мой питомец",manual:"Профиль",cloud:true)
        precondition(profile == "Профиль")
        let local = await state.profile(for:"Мой питомец",manual:"Профиль",cloud:false)
        precondition(local.contains("Локи") && local.contains("Профиль"))
        state.options.cloudRecall = true
        let shared = await state.profile(for:"Мой питомец",manual:"",cloud:true)
        precondition(shared.contains("Локи"))
        state.options.personal = false
        let empty = await state.profile(for:"Мой питомец",manual:"Профиль",cloud:false)
        precondition(empty.isEmpty && state.options.display == "Омни")
        state.options.personal = true
        let id = hit.first!.id
        state.book.remove(id,now:later)
        let merged = OmniNotebook.merge(rows,state.book.rows)
        precondition(merged == OmniNotebook.merge(state.book.rows,rows) && merged == OmniNotebook.merge(merged,merged))
        precondition(merged.first { $0.id == id }!.text.isEmpty && !merged.contains { $0.text.contains("Локи") })
        var localRows = state.book.rows
        var cloud = OmniSyncReply(rev: 1, items: rows, written: false)
        var writes = 0
        try await OmniSync.reconcile(read: { localRows }, apply: { localRows = $0 }, exchange: { rev, items in
            guard let rev, let items else { return cloud }
            writes += 1
            if writes == 1 {
                cloud = OmniSyncReply(rev:2,items:rows + [plan],written:false)
                localRows.append(OmniFact(text:"Зелёный чай",kind:.fact))
            } else {
                precondition(rev == 2)
                cloud = OmniSyncReply(rev:3,items:items,written:true)
            }
            return cloud
        })
        precondition(cloud.items == localRows && writes == 2 && localRows.contains(plan) && localRows.contains { $0.text == "Зелёный чай" })
        let store = OmniStore(owner:owner,directory:root)
        try store.save(state)
        let decoded = try store.load(), guest = try OmniStore(owner:nil,directory:root).load()
        precondition(decoded == state && guest.book.rows.isEmpty)
        try Data([0xff]).write(to:store.path)
        do { _ = try store.load(); fatalError("corruption hidden") } catch { }
        print("Memory capture, opt-ins, relevance, expiry, merge conflict, owner isolation and corrupt storage passed")

        var queue = OmniState()
        queue.options.proactive = true
        queue.observe("Мы разрабатываем OmniMind",chat:chat,now:now,calendar:calendar)
        let wake = now.addingTimeInterval(12*3600)
        precondition(queue.reminders.first?.next == wake)
        queue.observe("Что нового?",chat:chat,now:later,calendar:calendar)
        precondition(queue.reminders.isEmpty)
        queue.observe("Давай продолжим завтра",chat:chat,previous:"Как проверить кэш?",now:now,calendar:calendar)
        precondition(queue.reminders.first?.next == wake.addingTimeInterval(3600))
        queue.tick(now:wake,calendar:calendar)
        precondition(queue.notices.isEmpty)
        let ten = wake.addingTimeInterval(3600)
        queue.tick(now:ten,calendar:calendar)
        queue.tick(now:ten,calendar:calendar)
        precondition(queue.notices.count == 1 && queue.notices.first!.title.contains("кэш") && queue.reminders.isEmpty)
        queue.observe("Завтра продолжим проверять формулы",chat:chat,now:ten,calendar:calendar)
        precondition(queue.reminders.first!.next >= ten.addingTimeInterval(86400))
        let online = OmniState.draft("Следи за новостями о DESI каждый день в 9:00",chat:chat,now:now,calendar:calendar)!
        precondition(online.online == true && online.cadence == .daily && online.title == "DESI" && online.next == wake)
        var intel = OmniState()
        let miss = OmniCacheReading(chat:chat,model:"GGUF",prefill:3.54,reason:"префикс не сохранился")
        intel.observeCache(miss,miss,now:now,calendar:calendar)
        precondition(intel.reminders.isEmpty)
        intel.options.proactive = true
        intel.observeCache(nil,miss,now:now,calendar:calendar)
        precondition(intel.reminders.isEmpty)
        intel.observeCache(miss,miss,now:now,calendar:calendar)
        intel.observeCache(miss,miss,now:now,calendar:calendar)
        precondition(intel.reminders.count == 1 && intel.reminders[0].title.contains("3,5 с"))
        let draft = OmniState.draft("Напомни мне завтра в 10:00 проверить кэш",chat:chat,now:now,calendar:calendar)!
        precondition(draft.title == "проверить кэш" && draft.next == ten && draft.cadence == .once)
        let daily = OmniState.draft("Напомни каждый день в 9:15 открыть почту",chat:chat,now:now,calendar:calendar)!
        precondition(daily.title == "открыть почту" && daily.cadence == .daily && daily.next == wake.addingTimeInterval(900))
        precondition(OmniState.draft("Напомни через 5 минут посмотреть почту",chat:chat,now:now)?.next == now.addingTimeInterval(300))
        precondition(OmniState.draft("Как настроить напоминание?",chat:chat) == nil)
        queue = OmniState()
        queue.reminders = [draft,daily]
        queue.options.paused = true
        queue.tick(now:ten,calendar:calendar)
        precondition(queue.notices.isEmpty)
        queue.options.paused = false
        let future = ten.addingTimeInterval(8*86400)
        queue.tick(now:future,calendar:calendar)
        queue.tick(now:future,calendar:calendar)
        precondition(queue.notices.count == 2 && queue.reminders[0].done && queue.reminders[1].next > future)
        print("Draft times, recurrence, overdue coalescing, quiet hours, pause and check-ins passed")

        let routes = [OmniRoute(id:"paid",vision:true,free:false),OmniRoute(id:"variable",vision:true,free:true,variable:true),
                      OmniRoute(id:"coder",vision:false,free:true),OmniRoute(id:"reason",vision:nil,free:true),OmniRoute(id:"flash",vision:true,free:true)]
        precondition(OmniRoute.select(routes,query:"Analyse this code",image:false,selected:"paid") == "coder")
        precondition(OmniRoute.select(routes,query:"Тёмная энергия",image:false,selected:"flash") == "reason")
        precondition(OmniRoute.select(routes,query:"Код",image:true,selected:"coder") == "flash")
        precondition(OmniRoute.select(Array(routes.dropLast()),query:"",image:true,selected:"variable") == nil)
        let check = AppViewModel()
        check.openAgentAccount()
        check.agent.options.personal = true
        check.agent.options.learn = true
        check.rememberTurn(actual,chat:chat)
        precondition(check.agent.book.visible.count == 2 && check.agentToast?.message == "Память обновлена")
        precondition(check.handleAgentCommand("Запомни, что я люблю кофе",chat:chat) && check.agent.book.visible.count == 3)
        precondition(check.handleAgentCommand("Напомни завтра покормить Локи",chat:chat) && check.agentQuestion != nil)
        precondition(check.handleAgentCommand("в 10:00",chat:chat) && check.agentQuestion == nil)
        precondition(check.agent.reminders.count == 1 && check.pendingReminder == nil)
        check.undoReminder(check.agentToast!.undo!)
        precondition(check.agent.reminders.isEmpty)
        let vm = AppViewModel()
        vm.openAgentAccount()
        vm.agent.options.automatic = true
        try vm.checkAutoTariff("free")
        for model in ["paid","variable","missing"] {
            do { try vm.checkAutoTariff(model); fatalError("Allowed ineligible model") } catch {}
        }
        vm.agent.charge(at:Date())
        vm.agent.options.dailyCloudMax = 1
        do { try vm.checkAutoTariff("free"); fatalError("Exceeded daily cap") } catch {}
        precondition(vm.agent.count(at:Date().addingTimeInterval(172800)) == 0)
        vm.agent.reminders = [draft]
        vm.activeAccountID = UUID()
        vm.cloudEnabled = true
        vm.openAgentAccount()
        precondition(vm.agent.reminders.isEmpty && vm.agentReady)
        vm.agent.options.push = true
        vm.cloudBusy = true
        let removed = await vm.remoteCommand("device")
        precondition(removed && !vm.agent.options.push)
        vm.cloudBusy = false
        let jobID = UUID()
        vm.cloudAccount.response = """
        {"jobs":[{"id":"\(jobID.uuidString)","topic":"DESI","due":1,"cadence":0,"state":"done","ran":2,"report":"ok"}],"paused":false}
        """
        await vm.remoteCommand("list")
        await vm.remoteCommand("list")
        precondition(vm.agent.notices.count == 1 && vm.unreadAgentCount == 1)
        vm.cloudAccount.callback = { vm.activeAccountID = nil; vm.cloudEnabled = false; vm.openAgentAccount() }
        let stale = await vm.remoteCommand("list")
        precondition(!stale && vm.agent.notices.isEmpty && vm.agent.reminders == [draft] && !vm.remoteBusy)
        print("Automatic price and modality checks, budget, sign-out, notification deduplication and stale response handling passed")

        let first = LocalOpening(continuing:false,request:"Привет")
        let next = LocalOpening(continuing:true,request:"Тёмная энергия?")
        precondition(first.instruction == next.instruction && next.display("Привет, Женя! Ответ") == "Ответ")
        let template = Template.chatML(first.instruction)
        let a = template.preprocess("Привет",[],.suppressed)
        let history: [Chat] = [(.user,"Привет"),(.bot,"Добрый день!")]
        let b = template.preprocess("Тёмная энергия?",history,.suppressed)
        precondition(b.hasPrefix(a + "Добрый день!") && !template.preprocess("Продолжим",history,.none).contains("<think>"))
        let engine = TestEngine()
        engine.maxTokenCount = 4096
        precondition(engine.prepareContext(for:a))
        precondition(engine.prepareContext(for:b))
        precondition(engine.generationStats.reused == a.utf8.count && !engine.generationStats.rewindRejected)
        engine.canRewind = false
        precondition(engine.prepareContext(for:a + "Иной ответ"))
        precondition(engine.generationStats.reused == 0 && engine.generationStats.rewindRejected)
        print("ChatML prefix, greeting filter, prefill reuse and native rewind rejection passed")
    }
}
