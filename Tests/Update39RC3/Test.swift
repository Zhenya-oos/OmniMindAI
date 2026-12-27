import Foundation
@main struct Tests {
 static func main() throws {
  var n = 0
  func check(_ value: @autoclosure () -> Bool, _ label: String) { precondition(value(), label); n += 1 }
  let fixture = Data(#"{"data":[{"id":"new/free-text","billing":{"unit":"token","coefficient":{"input":0,"output":0}}},{"id":"new/paid-text","billing":{"unit":"token","coefficient":{"input":1,"output":2}}},{"id":"new/vision","kind":"imageToText","billing":{"unit":"token","coefficient":{"input":0,"output":0}}},{"id":"new/unknown"},{"id":"new/picture","kind":"image","billing":{"unit":"image","base_tokens":100,"coefficient":{"input":1,"output":1}}},{"id":"new/video","kind":"video"},{"id":"new/free-text"}]}"#.utf8)
  let rows = try AnyModelRoute.decode(fixture)
  check(rows.count == 6,"dedup")
  AnyModelRegistry.shared.replace(rows)
  check(rows[0].free && rows[0].isChat,"free text")
  check(rows[1].knownPrice && !rows[1].free,"paid text")
  check(rows[2].isChat && AnyModelCatalog.isVision(rows[2].id),"vision")
  check(!rows[3].knownPrice && !rows[3].free,"unknown not free")
  check(rows[4].knownPrice && !rows[4].isChat && ModelCatalogPolicy.isImage(rows[4].id),"image")
  check(!ModelCatalogPolicy.isChat(rows[5].id) && !ModelCatalogPolicy.isImage(rows[5].id),"video excluded")
  check(AnyModelCatalog.rawID(rows[0].id) == "new/free-text","wire identity")
  check(rows[0].id != "new/free-text","route namespace")
  let router: [[String:Any]] = [["id":"new/free-text","pricing":["prompt":"0","completion":"0"]],["id":"openrouter/auto","pricing":["prompt":"-1","completion":"-1"]],["id":"new/paid","pricing":["prompt":"0.1","completion":"0.1"]]]
  RouterPricingRegistry.shared.replace(router)
  check(AnyModelCatalog.isFreeRouter("new/free-text"),"zero price without suffix")
  check(!AnyModelCatalog.isFreeRouter("new/paid"),"paid")
  check(RouterPricingRegistry.shared.requiresConsent("openrouter/auto"),"variable consent")
  let snap = ChatCatalogSnapshot(text: rows.filter(\.isChat).map(\.id),router:["new/free-text","openrouter/auto","new/paid"],activeAny:rows.map(\.id),hasGoogle:false,hasAny:true,hasRouter:true,allowPaidRouter:true,eligibleAny:Set(rows.filter{$0.isChat && $0.free}.map(\.id)),includeAnyInCouncil:true,allowVariableRouter:false)
  check(!snap.chatIDs.contains("openrouter/auto") && !snap.councilIDs.contains("openrouter/auto"),"consent both surfaces")
  check(snap.chatIDs.contains(rows[0].id) && snap.chatIDs.contains("new/free-text"),"distinct provider routes")
  check(!snap.chatIDs.contains(rows[1].id) && !snap.chatIDs.contains(rows[3].id),"payment policy")
  check(ChatMediaCommand.imagePrompt("А ты не мог бы нарисовать изображение нашей планеты") != nil,"polite direct")
  let history: [(isUser:Bool,text:String,hasImage:Bool)] = [(true,"Нарисуй Землю",false),(false,"[image-prompt]Земля",true)]
  let prev = ChatMediaCommand.recentSuccessfulPrompt(history)
  check(prev == "Земля","stored prompt")
  let night = "А теперь покажи её с ночной стороны"
  check(ChatMediaCommand.contextualVariation(night,previous:prev)?.contains("ночной стороны") == true,"night context")
  let pending = ChatMediaCommand.pendingPrompt(history + [(true,night,false),(false,"Текстовое описание",false),(true,"Нет. Я просил изображение с ночной стороны. А не текстовое описание",false),(false,"Извините",false)])
  check(pending?.contains("ночной стороны") == true,"correction preserves pending")
  check(ChatMediaCommand.imagePrompt("Так запусти",pending:pending) == pending,"explicit retry")
  check(ChatMediaCommand.pendingPrompt(history + [(true,night,false),(false,"⚠️ Ошибка",false)]) == nil,"error clears pending")
  check(ChatMediaCommand.contextualVariation("А теперь расскажи о ней",previous:prev) == nil,"not visual")
  check(ChatMediaCommand.imagePrompt("Как ты создаёшь изображения?",pending:pending) == nil,"explanation")
  check(ChatMediaCommand.imagePrompt("Найди фотографию Земли",pending:pending) == nil,"retrieval")
  check(MarkdownTextPolicy.protectBoundarySpaces("энергия **меняется** со временем") == "энергия\u{00a0}**меняется**\u{00a0}со временем","visible boundaries")
  check(MarkdownTextPolicy.protectBoundarySpaces("`a **b** c`") == "`a **b** c`","code unchanged")
  check(SearchQueryPolicy.relevance(query:"Привет Омни. Не подскажешь что там по новым данным DESI?",title:"DESI collaboration latest cosmology results",url:"https://desi.lbl.gov/news",snippet:"Dark energy measurements") > 0,"scientific acronym")
  check(SearchQueryPolicy.retryTerms("новые данные DESI космологии").contains("космологии"),"retry whole words")
  let journal = APIRequestJournal.shared; journal.clear()
  let trace = APIRequestTrace(provider:"OpenRouter",purpose:"Чат",model:"new/paid")
  trace.read(["model":"new/actual","usage":["prompt_tokens":12,"completion_tokens":9,"cost":0.000324] as [String:Any]])
  trace.success(); trace.finish()
  let item = journal.snapshot().first
  check(item?.actual == "new/actual" && item?.input == 12 && item?.output == 9 && item?.costUSD == 0.000324,"actual usage")
  for _ in 0..<220 { APIRequestTrace(provider:"AnyModel",purpose:"Чат",model:"secret with spaces").finish() }
  check(journal.snapshot().count == 200 && journal.snapshot().first?.requested == "—","bounded sanitized journal")
  check(!MediaGenerationPolicy.videoEnabled,"video disabled")
  print("RC3: \(n) checks passed (offline fixtures)")
 }
}
