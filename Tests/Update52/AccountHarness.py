"""Run production refresh and credential writes without touching Security.framework or a real account."""
import sys
from pathlib import Path
src = Path("OmniMindAI/Services")
key = (src/"KeychainService.swift").read_text()
key = key[key.index("final class KeychainService"):key.index("// MARK: - OpenRouter")]
key = key.replace("as CFDictionary","as [String:Any]")
auth = (src/"CloudAccountService.swift").read_text()
session = auth[auth.index("struct CloudUser"):auth.index("@MainActor")]
state = auth[auth.index("    private var refresh:"):auth.index("    override init()")]
functions = auth[auth.index("    private func persist("):auth.index("    func request(")]
functions += auth[auth.index("    private func json("):auth.index("    private func accept(")]
functions += auth[auth.index("    func accessToken()"):]
Path(sys.argv[1]).write_text("import Foundation\n" + key + session + """
@MainActor final class Login {
    var session: CloudSession?
    var recoveryRequired = false
    var requests = 0
    var fail = false
    func request(_ path: String, body:Data? = nil, token:String? = nil) async throws -> Data {
        if path.contains("logout") { return Data() }
        requests += 1
        let user = session!.user
        try await Task.sleep(nanoseconds:40_000_000)
        if fail { throw URLError(.timedOut) }
        return try JSONEncoder().encode(CloudSession(access_token:"new",refresh_token:"rotated",expires_in:3600,user:user))
    }
""" + state + functions)

