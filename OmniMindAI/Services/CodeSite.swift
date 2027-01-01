import Foundation

struct CodeSite {
    let files:[String:Data]
    let address:URL?
    static let policy = "default-src 'none'; script-src omni-local: 'unsafe-inline'; style-src omni-local: 'unsafe-inline'; img-src omni-local: data: blob:; media-src omni-local: data: blob:; font-src omni-local: data:; connect-src omni-local:; base-uri 'none'; form-action 'none'; frame-src 'none'; object-src 'none'; worker-src 'none'"
    static func canRun(_ path:String) -> Bool {
        ["html","htm","js","mjs","css"].contains((path as NSString).pathExtension.lowercased())
    }
    static func entry(_ entries:[OmniCode.Entry]) -> String? {
        let pages = entries.map(\.path).filter { ["html","htm"].contains(($0 as NSString).pathExtension.lowercased()) }
        return pages.sorted { a,b in
            func rank(_ p:String) -> Int {
                ((p as NSString).lastPathComponent.lowercased() == "index.html" ? 0 : 1000) + p.components(separatedBy:"/").count
            }
            return rank(a) < rank(b)
        }.first ?? entries.first(where:{ canRun($0.path) })?.path
    }
    static let types = ["html":"text/html","htm":"text/html","css":"text/css","js":"text/javascript","mjs":"text/javascript","png":"image/png","jpeg":"image/jpeg","jpg":"image/jpeg","webp":"image/webp","gif":"image/gif","svg":"image/svg+xml","woff":"font/woff","woff2":"font/woff2","ico":"image/x-icon","json":"application/json","mp3":"audio/mpeg","wav":"audio/wav","mp4":"video/mp4"]
    init(_ entries:[OmniCode.Entry], _ path:String) {
        var resources = [String:Data]()
        for item in entries {
            let ext = (item.path as NSString).pathExtension.lowercased()
            if Self.types[ext] != nil { resources[item.path] = item.data }
        }
        let ext = (path as NSString).pathExtension.lowercased()
        var start = path
        if ["css","js","mjs"].contains(ext) {
            let file = (path as NSString).lastPathComponent
            let url = file.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? ""
            start = String(path.dropLast(file.count)) + UUID().uuidString + ".html"
            let demo = ext == "css"
                ? "<link rel='stylesheet' href='./\(url)'><main><h1>Omni Code</h1><p>Образец страницы</p><button>Пример кнопки</button></main>"
                : "<script>for(const k of ['log','warn','error']) console[k]=(...a)=>document.querySelector('pre').append(a.join(' ')+'\\n'); window.onerror=(m)=>console.error(m)</script><pre></pre><script \(ext == "mjs" ? "type='module'" : "") src='./\(url)'></script>"
            resources[start] = Data(("<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width, initial-scale=1'>" + demo).utf8)
        }
        files = resources
        var parts = URLComponents()
        parts.scheme = "omni-local"; parts.host = "project"; parts.path = "/" + start
        address = parts.url
    }
}
