"""Compile the production prefill routine against deterministic cache operations."""
from pathlib import Path
import sys
source = Path('Vendor/LLM/Sources/LLM/LLM.swift').read_text()
body = source[source.index('    public struct GenerationStats'):source.index('    private func clearBatch()')]
Path(sys.argv[1],'Engine.swift').write_text("""import Foundation
enum OmniLocalVisionBridge {
    static func footprint() -> UInt64 { 320000000 }
    static func availableBytes() -> UInt64 { 1000000000 }
}
final class TestEngine {
    var context = 0, batch = 0, maxTokenCount = 128
    var tokensRead = 0
    var tokenBuffer = [Int](), contextTokens = [Int]()
    var shouldContinuePredicting = false, isInterrupted = false
    var canRewind = true, failDecode = false
    var currentTokenCount:Int32 = 0
    var nullToken = -1
    enum Limit { case time }
    var generationLimit:Limit?
    var generationStarted = 0.0
    struct Params { let n_ubatch = 3 }
    let params = Params()
    func encode(_ s:String) -> [Int] { s.utf8.map { Int($0) } }
    func resetContext() { contextTokens.removeAll() }
    func clearBatch() {}
    func addToBatch(token:Int,pos:Int32,isLogit:Bool) { tokensRead += 1 }
    func llama_get_memory(_ n:Int) -> Int { n }
    func llama_memory_seq_rm(_ n:Int,_ id:Int,_ begin:Int32,_ end:Int) -> Bool { canRewind }
    func llama_decode(_ n:Int,_ batch:Int) -> Int { failDecode ? 1 : 0 }
""" + body + '}')
