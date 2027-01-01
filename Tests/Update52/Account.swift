import Foundation

// Each test receives a new process. No system credentials or network connection.
let kSecClass = "class", kSecClassGenericPassword = "password", kSecAttrAccount = "account"
let kSecReturnData = "data", kSecMatchLimit = "limit", kSecMatchLimitOne = "first"
let kSecValueData = "value", kSecAttrAccessible = "access", kSecAttrAccessibleWhenUnlockedThisDeviceOnly = "local"
let errSecItemNotFound = -1, errSecSuccess = 0, errSecDuplicateItem = -2
var saved = [String:Data](), blocked = false, race = false
func SecItemUpdate(_ query:[String:Any],_ attrs:[String:Any])->Int {
    let name = query[kSecAttrAccount] as! String
    if saved[name] == nil { return errSecItemNotFound }
    if blocked { return -3 }
    saved[name] = attrs[kSecValueData] as? Data
    return errSecSuccess
}
func SecItemAdd(_ query:[String:Any],_ unused:AnyObject?)->Int {
    let name = query[kSecAttrAccount] as! String
    if blocked { return -3 }
    if race { saved[name] = Data(); race = false; return errSecDuplicateItem }
    saved[name] = query[kSecValueData] as? Data
    return errSecSuccess
}
func SecItemCopyMatching(_ query:[String:Any],_ result:inout AnyObject?)->Int {
    guard let data = saved[query[kSecAttrAccount] as! String] else { return errSecItemNotFound }
    result = data as NSData
    return errSecSuccess
}
func SecItemDelete(_ query:[String:Any])->Int {
    if blocked { return -3 }
    return saved.removeValue(forKey:query[kSecAttrAccount] as! String) == nil ? errSecItemNotFound : errSecSuccess
}
@main struct LoginTest {
    @MainActor static func main() async throws {
        let keys = KeychainService.shared
        blocked = true
        precondition(!keys.save("one", for:.geminiAPIKey))
        blocked = false
        race = true
        precondition(keys.save("one", for:.geminiAPIKey))
        blocked = true
        precondition(!keys.save("two", for:.geminiAPIKey) && !keys.save("",for:.geminiAPIKey))
        precondition(keys.read(for:.geminiAPIKey) == "one")
        blocked = false
        precondition(keys.save("",for:.geminiAPIKey) && keys.save("",for:.geminiAPIKey))

        let vm = Login()
        let old = CloudSession(access_token:"old",refresh_token:"first",expires_in:0,user:CloudUser(id:UUID(),email:nil))
        vm.session = old
        async let a = vm.accessToken()
        async let b = vm.accessToken()
        async let c = vm.accessToken()
        let tokens = try await [a,b,c]
        precondition(tokens == ["new","new","new"] && vm.requests == 1)
        vm.session = old
        vm.fail = true
        do { _ = try await vm.accessToken(); preconditionFailure() } catch is URLError {}
        vm.fail = false
        let token = try await vm.accessToken()
        precondition(token == "new" && vm.requests == 3)
        vm.session = old
        let pending = Task { try await vm.accessToken() }
        while vm.requests == 3 { await Task.yield() }
        await vm.signOut()
        do { _ = try await pending.value; preconditionFailure() } catch is CancellationError {}
        precondition(vm.session == nil && keys.read(for:.cloudSession) == nil)
        print("Key persistence failures, duplicate insert, concurrent refresh, retry and logout passed")
    }
}
