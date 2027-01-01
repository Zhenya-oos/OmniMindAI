import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class FixtureHTTP {
    static let shared = FixtureHTTP()
    struct Bytes: AsyncSequence {
        typealias Element = UInt8
        var lines: AsyncStream<String>
        func makeAsyncIterator() -> AsyncStream<UInt8>.Iterator {
            AsyncStream<UInt8> { $0.finish() }.makeAsyncIterator()
        }
    }
    var sent = [[String:Any]]()
    var queue = [(Int,String)]()
    func data(for request:URLRequest) async throws -> (Data,URLResponse) {
        sent.append(try JSONSerialization.jsonObject(with:request.httpBody!) as! [String:Any])
        let item = queue.removeFirst()
        return (Data(item.1.utf8),HTTPURLResponse(url:request.url!,statusCode:item.0,httpVersion:nil,headerFields:nil)!)
    }
    func bytes(for request:URLRequest) async throws -> (Bytes,URLResponse) {
        let (data,response) = try await self.data(for:request)
        let lines = AsyncStream<String> { continuation in
            for line in String(decoding:data,as:UTF8.self).components(separatedBy:"\n") {
                continuation.yield(line)
            }
            continuation.finish()
        }
        return (Bytes(lines:lines),response)
    }
}

@main struct ProviderTest {
    @MainActor static func main() async throws {
        let web = FixtureHTTP.shared
        let text = "С детства собираю марки"
        let message = ChatMessage(content:text)
        var options = OmniOptions()
        options.learn = true
        let turn = OmniTurn(epoch:UUID(),chat:UUID(),user:message.id,input:text,cloud:true,options:options,references:[])
        let act = OmniAction(op:"create",quote:text,text:"Я коллекционирую марки",kind:"interest")
        let bytes = try JSONEncoder().encode(OmniProposal(actions:[act],reply:"Какие именно?"))
        let args = String(decoding:bytes,as:UTF8.self)
        let function: [String:Any] = ["name":OmniTools.name,"arguments":args]
        let row: [String:Any] = ["tool_calls":[["index":0,"function":function]]]
        func json(_ data: [String:Any]) -> String {
            String(decoding:try! JSONSerialization.data(withJSONObject:data),as:UTF8.self)
        }
        func verify(_ value:String) {
            let pair = OmniWire.unpack(value)
            precondition(pair.0 == "Какие именно?" && pair.1?.actions == [act])
        }
        let chat = json(["choices":[["message":row,"finish_reason":"tool_calls"]]])
        let stream = "data: " + json(["choices":[["delta":row,"finish_reason":"tool_calls"]]]) + "\ndata: [DONE]"
        let service = AnyModelService.shared
        let model = AnyModelCatalog.nano
        let catalog = json(["data":[["id":model,"supported_parameters":["tools"]]]])
        AnyModelRegistry.shared.replace(try AnyModelRoute.decode(Data(catalog.utf8)))
        let update: @MainActor (String)->Void = { raw in
            precondition(!OmniWire.visible(raw,streaming:true).contains("actions"))
        }
        for streaming in [false,true] {
            web.queue = [(200,streaming ? stream : chat)]
            let reply = try await service.chat(messages:[message],model:model,key:"fixture",profile:"",search:nil,system:"",streaming:streaming,onUpdate:update,agentTurn:turn)
            verify(reply.text)
            precondition(web.sent.last?["tools"] != nil)
        }
        let broken = "data: " + json(["choices":[["delta":row]]])
        for bad in [broken,stream.replacingOccurrences(of:#""finish_reason":"tool_calls""#,with:#""finish_reason":"length""#)] {
            web.queue = [(200,bad)]
            let value = try await service.chat(messages:[message],model:model,key:"fixture",profile:"",search:nil,system:"",streaming:true,onUpdate:update,agentTurn:turn)
            precondition(OmniWire.unpack(value.text).1 == nil && value.text.contains("Действия не выполнены"))
        }
        let plain = json(["choices":[["message":["content":"Какие именно?\n[[OMNI]]" + args],"finish_reason":"stop"]]])
        web.queue = [(400,""),(200,plain)]
        let status = ChatMessage(content:"internal-status-marker",role:.system)
        APIRequestJournal.shared.clear()
        let fallback = try await service.chat(messages:[status,message],model:model,key:"fixture",profile:"",search:nil,system:"",streaming:false,onUpdate:update,agentTurn:turn)
        verify(fallback.text)
        precondition(APIRequestJournal.shared.snapshot().map(\.status) == ["Успех"])
        precondition(!json(web.sent.last!).contains("internal-status-marker"))
        precondition(web.sent.last?["tools"] == nil && web.queue.isEmpty)
        let router = OpenRouterService()
        RouterPricingRegistry.shared.replace([["id":"sample/model","supported_parameters":["tools"]]])
        web.queue = [(200,stream),(200,chat)]
        for streaming in [true,false] {
            let reply = try await router.generateChatResponse(messages:[message],model:"sample/model",apiKey:"fixture",userProfile:"",onUpdate:streaming ? update : nil,agentTurn:turn)
            verify(reply)
            precondition(web.sent.last?["tools"] != nil)
        }
        let google: [String:Any] = ["name":OmniTools.name,"args":try JSONSerialization.jsonObject(with:bytes)]
        let parts = [["functionCall":google]]
        web.queue = [(200,"data: " + json(["candidates":[["content":["parts":parts],"finishReason":"STOP"]]]))]
        let g = try await GeminiService.shared.generateChatResponseWithTools(messages:[message],model:"fixture",apiKey:"fixture",userProfile:"",enableFileTool:false,onUpdate:update,agentTurn:turn)
        verify(g.text)
        precondition(web.sent.last?["tools"] != nil && web.queue.isEmpty)
        let generic = "data: " + json(["candidates":[["content":["parts":[["text":"Какие именно?\n[[OMNI]]" + args]]],"finishReason":"STOP"]]])
        web.queue = [(400,""),(200,generic)]
        APIRequestJournal.shared.clear()
        let same = try await GeminiService.shared.generateChatResponse(messages:[message],model:"fixture",apiKey:"fixture",userProfile:"",agentTurn:turn)
        verify(same)
        precondition(APIRequestJournal.shared.snapshot().map(\.status) == ["Успех"])
        precondition(web.sent.last?["tools"] == nil && web.queue.isEmpty)
        let odd = json(["data":[["id":"sample/vision","capabilities":["input_modalities":["image"],"tools":"auto"]]]])
        let vision = try AnyModelRoute.decode(Data(odd.utf8)).first
        precondition(vision?.modalities == ["image"] && vision?.supportsTools == nil)
        let limited = json(["data":[["id":model,"context_length":8192,"capabilities":["input_modalities":["text"]]]]])
        AnyModelRegistry.shared.replace(try AnyModelRoute.decode(Data(limited.utf8)))
        precondition(AnyModelRegistry.shared.route(model)?.contextLength == 8192 && AnyModelCatalog.visionSupport(model) == false)
        var photo = message
        photo.attachments = [ChatAttachment(mimeType:"image/png",isImage:true,base64Data:"AQID")]
        let before = web.sent.count
        do {
            _ = try await service.chat(messages:[photo],model:model,key:"fixture",profile:"",search:nil,system:"",streaming:false,onUpdate:update)
            preconditionFailure("Accepted an image on a text-only route")
        } catch { precondition(web.sent.count == before) }
        precondition(!RouterPricingRegistry.isFree(["pricing":["prompt":"0","completion":NSNull()]]))
        print("Offline production chat adapters: AnyModel, OpenRouter, Gemini, tool-only replies and unsupported tool fallback passed")
    }
}
