import SwiftUI
import WebKit

private final class ChartHandle: ObservableObject {
    weak var web: WKWebView?
}
private struct ChartSurface: UIViewRepresentable {
    let spec:String
    let handle:ChartHandle
    func makeUIView(context:Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame:.zero,configuration:config)
        web.isOpaque = false
        web.scrollView.isDirectionalLockEnabled = true
        handle.web = web
        web.loadHTMLString(OmniScience.page(spec),baseURL:nil)
        return web
    }
    func updateUIView(_ web:WKWebView,context:Context) {}
}
struct ScienceCard: View {
    let spec:String
    @State private var fullscreen = false
    var body:some View {
        ChartPanel(spec:spec,expanded:false) { fullscreen = true }
            .fullScreenCover(isPresented:$fullscreen) {
                ChartPanel(spec:spec,expanded:true) { fullscreen = false }
            }
    }
}
private struct ChartPanel: View {
    let spec:String
    let expanded:Bool
    let toggle:()->Void
    @StateObject private var handle = ChartHandle()
    @State private var file:CodeShareItem?
    @State private var folder:URL?
    @State private var failure:String?
    var body:some View {
        VStack(spacing:4) {
            HStack {
                Label("График",systemImage:"chart.xyaxis.line").font(.headline)
                Spacer()
                Menu {
                    ForEach(["CSV","SVG","PNG","HTML"],id:\.self) { format in
                        Button(format) { export(format) }
                    }
                } label:{ Image(systemName:"square.and.arrow.up").frame(width:44,height:44) }
                .accessibilityLabel("Экспорт графика")
                Button(action:toggle) {
                    Image(systemName:expanded ? "xmark" : "arrow.up.left.and.arrow.down.right").frame(width:44,height:44)
                }.accessibilityLabel(expanded ? "Закрыть" : "На весь экран")
            }.padding(.horizontal,10)
            ChartSurface(spec:spec,handle:handle).id(spec)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
        }.frame(height:expanded ? nil : 480)
        .background(.thinMaterial,in:RoundedRectangle(cornerRadius:16))
        .clipShape(RoundedRectangle(cornerRadius:16))
        .sheet(item:$file,onDismiss:{
            if let folder { try? FileManager.default.removeItem(at:folder) }
            folder = nil
        }) { CodeActivities(url:$0.url) }
        .alert("Экспорт",isPresented:Binding(get:{failure != nil},set:{if !$0 {failure=nil}})) {
            Button("OK"){failure=nil}
        } message:{Text(failure ?? "")}
    }
    private func export(_ format:String) {
        guard let web=handle.web else { return }
        let ext=format.lowercased()
        func save(_ data:Data?) {
            guard let data,!data.isEmpty else { failure="Нет данных для экспорта."; return }
            do {
                let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
                let url=root.appendingPathComponent("Graph."+ext)
                try data.write(to:url,options:.atomic)
                folder=root
                file=CodeShareItem(url:url)
            } catch { failure=error.localizedDescription }
        }
        if ext=="html" { save(Data(OmniScience.page(spec).utf8)); return }
        if ext=="png" { web.takeSnapshot(with:nil) { image,_ in save(image?.pngData()) }; return }
        web.evaluateJavaScript("window.getChart('\(ext)')") { value,_ in save((value as? String).map { Data($0.utf8) }) }
    }
}
