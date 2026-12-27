import Foundation

@main struct PerformanceTests {
    static func main() {
        var checks = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            precondition(condition(), label); checks += 1
        }
        let text = ["gemini-2.5-flash", "gemma-3-4b", "gemini-live-preview", "cx/gpt-6.2-sol", "am/free", "am/removed"]
        let router = ["openrouter/free", "baidu/ernie:free", "openai/gpt-4o", "baidu/ernie:free", "vendor/image-generator", "cx/gpt-6.2-sol"]
        let active = ["cx/gpt-6.2-sol", "am/free"]
        // Independent legacy implementation: check ordering, route precedence and all key/tier combinations.
        func legacy(_ text: [String], _ router: [String], _ active: [String], _ google: Bool, _ any: Bool, _ connected: Bool, _ paid: Bool) -> (loaded: [String], council: [String], chat: [String]) {
            func loaded() -> [String] { MediaGenerationPolicy.merged(text, with: router).filter(ModelCatalogPolicy.isChat) }
            func council() -> [String] { connected ? loaded().filter { router.contains($0) } : [] }
            let chat = loaded().filter { id in
                if router.contains(id) { return council().contains(id) && (AnyModelCatalog.isFreeRouter(id) || paid) }
                if AnyModelCatalog.isRoute(id) { return active.contains(id) && any }
                return ModelCatalogPolicy.googleChat(id, methods: ["generateContent"]) && !id.contains("/") && google
            }
            return (loaded(), council(), chat)
        }
        for google in [false,true] { for any in [false,true] { for connected in [false,true] { for paid in [false,true] {
            let expected = legacy(text,router,active,google,any,connected,paid)
            let actual = ChatCatalogSnapshot(text: text, router: router, activeAny: active, hasGoogle: google, hasAny: any, hasRouter: connected, allowPaidRouter: paid)
            check(actual.loaded == expected.loaded && actual.council == expected.council && actual.chat == expected.chat, "legacy parity for keys and tariff")
            check(actual.chatIDs == Set(expected.chat) && actual.councilIDs == Set(expected.council), "membership matches lists")
        } } } }
        let routes = (0..<270).map { "vendor\($0 % 20)/model-\($0)" + ($0 % 3 == 0 ? ":free" : "") }
        let cache = ChatCatalogCache()
        var builds = 0
        var paid = false
        func snapshot() -> ChatCatalogSnapshot {
            cache.resolve {
                builds += 1
                return ChatCatalogSnapshot(text: text, router: routes, activeAny: active, hasGoogle: true, hasAny: true, hasRouter: true, allowPaidRouter: paid)
            }
        }
        let startedOld = Date()
        let old = legacy(text,routes,active,true,true,true,false)
        let oldSeconds = Date().timeIntervalSince(startedOld)
        let startedNew = Date()
        let first = snapshot()
        let newSeconds = Date().timeIntervalSince(startedNew)
        check(first.chat == old.chat && first.council == old.council, "270 routes parity")
        check(first.chat.count == 94, "only free OpenRouter routes and eligible configured routes")
        let startedReads = Date()
        for _ in 0..<10_000 {
            let cached = snapshot()
            check(cached.chat.count == first.chat.count && cached.routerIDs.contains(routes[0]), "cached read")
        }
        let readsSeconds = Date().timeIntervalSince(startedReads)
        check(builds == 1, "10,000 reads use one build")
        paid = true; cache.invalidate(); cache.invalidate()
        check(snapshot().chat.count == 274 && builds == 2, "tariff invalidation coalesces")
        paid = false; cache.invalidate()
        check(snapshot().chat.count == 94 && builds == 3, "paid routes removed immediately")
        let removed = ChatCatalogSnapshot(text: text, router: Array(routes.dropFirst()), activeAny: [], hasGoogle: false, hasAny: false, hasRouter: true, allowPaidRouter: false)
        check(!removed.chatIDs.contains(routes[0]) && !removed.chatIDs.contains("am/free"), "removed routes unavailable")
        print(String(format: "270-route catalog: legacy %.3f ms; cold snapshot %.3f ms; 10,000 cache reads %.3f ms", oldSeconds*1000,newSeconds*1000,readsSeconds*1000))
        print("Update 3.9 RC2: \(checks) assertions passed (synthetic catalog; not device FPS)")
    }
}
