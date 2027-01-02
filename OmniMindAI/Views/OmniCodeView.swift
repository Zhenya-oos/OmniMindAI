import SwiftUI
import UIKit

struct CodeShareItem: Identifiable {
    let id = UUID()
    let url:URL
}

struct CodeActivities: UIViewControllerRepresentable {
    let url:URL
    func makeUIViewController(context:Context) -> UIActivityViewController {
        UIActivityViewController(activityItems:[url],applicationActivities:nil)
    }
    func updateUIViewController(_ controller:UIActivityViewController,context:Context) {}
}

struct CodeSaveButton: View {
    let name:String
    var title = "Сохранить"
    var compact = false
    let produce: () throws -> Data
    @State private var share:CodeShareItem?
    @State private var directory:URL?
    @State private var busy = false
    @State private var failure:String?
    var body: some View {
        Button {
            guard !busy else { return }
            busy = true
            let make = produce
            let label = (name as NSString).lastPathComponent
            Task {
                defer { busy = false }
                do {
                    let url = try await Task.detached(priority:.userInitiated) {
                        var names = Set<String>(), dirs = Set<String>()
                        try ProjectArchive.validate(label,names:&names,directories:&dirs)
                        let data = try make()
                        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
                        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                        let file = folder.appendingPathComponent(label)
                        do { try data.write(to:file,options:.atomic) }
                        catch { try? FileManager.default.removeItem(at:folder); throw error }
                        return file
                    }.value
                    directory = url.deletingLastPathComponent()
                    share = CodeShareItem(url:url)
                } catch { failure = error.localizedDescription }
            }
        } label: {
            if busy { ProgressView().controlSize(.small) }
            else if compact { Image(systemName:"square.and.arrow.up") }
            else { Label(title,systemImage:"square.and.arrow.up") }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title + " · " + name)
        .disabled(busy)
        .sheet(item:$share,onDismiss:{
            if let directory { try? FileManager.default.removeItem(at:directory) }
            directory = nil
        }) { item in CodeActivities(url:item.url) }
        .alert("Файл не сохранён",isPresented:Binding(get:{ failure != nil },set:{ if !$0 { failure = nil } })) {
            Button("Закрыть",role:.cancel) {}
        } message:{ Text(failure ?? "") }
    }
}

struct CodeFileCard: View {
    let file:ChatAttachment
    let messageID:UUID
    @State private var workspace = false
    private struct Playback:Identifiable {
        let id = UUID()
        let entry:OmniCode.Entry
    }
    @State private var playback:Playback?
    @State private var runError = false
    var body: some View {
        HStack(spacing:12) {
            Button { workspace = true } label:{
                HStack(spacing:10) {
                    Image(systemName:!file.fileName.lowercased().hasSuffix(".zip") ? "chevron.left.forwardslash.chevron.right" : "doc.zipper")
                        .foregroundStyle(OmniTheme.neonHorizontalGradient).font(.title2)
                        .frame(width:40,height:40).background(.cyan.opacity(0.1),in:RoundedRectangle(cornerRadius:11))
                    VStack(alignment:.leading,spacing:4) {
                        Text(file.fileName).font(.subheadline.bold()).lineLimit(2)
                        Text(file.mimeType == OmniCode.changesType ? "Изменения · ZIP" : "Omni Code · открыть").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if CodeSite.canRun(file.fileName) {
                Button {
                    let source = file
                    Task {
                        let data = await Task.detached(priority:.userInitiated) { source.binaryBytes }.value
                        guard let data else { runError = true; return }
                        playback = Playback(entry:.init(path:source.fileName,data:data,mode:0o100644))
                    }
                } label:{ Image(systemName:"play.circle.fill").font(.title2) }
                .accessibilityLabel("Запустить")
            }
            CodeSaveButton(name:file.fileName,compact:true) {
                guard let data = file.binaryBytes else { throw DocumentInput.problem("Файл недоступен.") }
                return data
            }.padding(.horizontal,4)
        }
        .padding(12).tint(OmniTheme.neonCyan).oledCard(cornerRadius:16,elevated:true)
        .fullScreenCover(item:$playback) { item in
            CodeWebScreen(entries:[item.entry],path:item.entry.path)
        }
        .alert("Файл недоступен",isPresented:$runError) { Button("Закрыть",role:.cancel) {} }
        .sheet(isPresented:$workspace) { OmniCodeWorkspace(initial:messageID) }
    }
}

struct CodeBlockTools: View {
    let language:String
    let code:String
    var body: some View {
        let path = OmniCode.suggested(language)
        let bytes = Data(code.utf8)
        HStack(spacing:16) {
            CodeSaveButton(name:path,title:"Сохранить как файл") { bytes }
            Spacer(minLength:0)
            CodeRunButton(entries:[.init(path:path,data:bytes,mode:0o100644)],path:path)
        }.font(.caption.weight(.medium)).tint(OmniTheme.neonCyan).padding(12)
    }
}

// One load per selection. Keep the current and previous snapshots only while browsing.
private struct CodeSelection:Identifiable {
    let id = UUID()
    let path:String
    let creating:Bool
}

struct OmniCodeWorkspace:View {
    @EnvironmentObject private var app:AppViewModel
    @Environment(\.dismiss) private var dismiss
    var initial:UUID? = nil
    @State private var owner:UUID?
    @State private var versions:[CodeRevision] = []
    @State private var selection:UUID?
    @State private var snapshot:CodeSnapshot?
    @State private var open:CodeSelection?
    @State private var query = ""
    @State private var changedOnly = false
    @State private var failure:String?
    @State private var saving = false
    @State private var restore = false

    private var latest:Bool { selection == versions.first?.id }
    @State private var project:UUID?
    private var heads:[CodeRevision] { CodeIntent.heads(app.currentMessages) }
    private var name:String {
        guard let i = versions.firstIndex(where:{ $0.id == selection }) else { return "Новый проект" }
        return "Версия \(versions.count-i)"
    }
    var body:some View {
        NavigationStack {
            List {
                Section {
                    if !heads.isEmpty {
                        Picker("Проект",selection:$project) {
                            ForEach(heads.indices,id:\.self) { i in
                                Text("№\(i+1) · \(heads[i].name)").tag(Optional(heads[i].projectID))
                            }
                            Text("Новый проект").tag(nil as UUID?)
                        }.onChange(of:project) { _,_ in
                            if versions.first?.projectID != project { reload(nil) }
                        }
                        if let i = heads.firstIndex(where:{ $0.projectID == project }) {
                            Button("Упомянуть в чате") {
                                app.inputText += (app.inputText.isEmpty ? "" : " ") + "Проект №\(i+1) — "
                                dismiss()
                            }
                        }
                    }
                } footer:{ Text("Пиши в обычном чате. Для правки укажи имя файла или номер проекта. Просмотр здесь не отправляет исходники модели.") }
                if !versions.isEmpty {
                    Section {
                        Picker("История",selection:$selection) {
                            ForEach(versions.indices,id:\.self) { i in
                                let v = versions[i]
                                Text("№\(versions.count-i) · \(v.time.formatted(date:.abbreviated,time:.shortened))").tag(Optional(v.id))
                            }
                        }
                        if let current = snapshot, current.revision == selection {
                            actions(current)
                        } else if let failure { Text(failure).foregroundStyle(.orange) }
                        else { ProgressView("Читаем файлы…") }
                    }
                    if let current = snapshot, current.revision == selection { files(current) }
                } else {
                    Section {
                        Button { open = CodeSelection(path:"",creating:true) } label:{
                            Label("Создать файл",systemImage:"doc.badge.plus")
                        }
                        Button("Пример запроса для игры") {
                            app.inputText = "Создай браузерную игру с сенсорным управлением в одном файле index.html."
                            dismiss()
                        }.disabled(!app.inputText.isEmpty || app.isSending)
                    } footer:{ Text("Версии будут храниться вместе с этим чатом. Временный чат не сохраняется.") }
                }
                if let failure, snapshot != nil || versions.isEmpty { Text(failure).foregroundStyle(.orange) }
            }
            .disabled(saving)
            .overlay { if saving { ProgressView().padding().background(.regularMaterial,in:Capsule()) } }
            .searchable(text:$query,prompt:"Путь или имя файла")
            .navigationTitle("Omni Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Готово") { dismiss() }.disabled(saving) } }
            .onAppear {
                if owner == nil {
                    owner = app.currentSessionID
                    project = heads.last?.projectID
                    reload(initial)
                }
            }
            .onChange(of:app.currentSessionID) { _,_ in dismiss() }
            .task(id:selection) { await load() }
            .confirmationDialog("Вернуть эту версию?",isPresented:$restore) {
                Button("Сделать актуальной") { save(path:nil,text:nil,create:false) }
            } message: { Text("Она сохранится новой версией. Прежние файлы останутся в истории.") }
            .sheet(item:$open) { item in
                CodeEditor(path:item.path,creating:item.creating,snapshot:snapshot,editable:latest && !app.isSending) { path,text in
                    open = nil
                    save(path:path,text:text,create:item.creating)
                }
            }
        }
        .preferredColorScheme(.dark).tint(OmniTheme.neonCyan)
    }

    private func reload(_ id:UUID?) {
        let messages = app.currentMessages
        var target = project
        var item:CodeRevision?
        if let id, let index = messages.firstIndex(where:{ $0.id == id }) {
            item = messages[...index].reversed().lazy.compactMap(CodeRevision.init).first
            target = messages[index].projectID ?? item?.projectID
        }
        project = target
        versions = messages.reversed().compactMap(CodeRevision.init).filter { $0.projectID == target }
        selection = versions.first(where:{ $0.id == item?.id })?.id ?? versions.first?.id
    }
    @MainActor private func load() async {
        snapshot = nil
        failure = nil
        changedOnly = false
        guard let i = versions.firstIndex(where:{ $0.id == selection }) else { return }
        let current = versions[i]
        let previous = i+1 < versions.count ? versions[i+1] : nil
        do {
            let loaded = try await Task.detached(priority:.userInitiated) { try CodeSnapshot(current,prior:previous) }.value
            if !Task.isCancelled, current.id == selection { snapshot = loaded }
        } catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }
    @ViewBuilder private func actions(_ current:CodeSnapshot) -> some View {
        if let page = current.entryPoint { CodeRunButton(entries:current.entries,path:page) }
        CodeSaveButton(name:"Project.zip",title:"Весь проект · ZIP") { try OmniCode.zip(current.all) }
        if let data = current.delta?.archive {
            CodeSaveButton(name:"Changes.zip",title:"Только изменения · ZIP") { data }
            Toggle("Только изменения",isOn:$changedOnly)
        }
        if current.previousUnavailable { Text("Предыдущая версия недоступна для сравнения.").font(.caption) }
        if !latest {
            Button { restore = true } label:{ Label("Вернуть эту версию",systemImage:"arrow.uturn.backward") }.disabled(app.isSending)
        } else {
            Button { open = CodeSelection(path:"",creating:true) } label:{ Label("Добавить файл",systemImage:"doc.badge.plus") }.disabled(app.isSending)
        }
    }

    private func files(_ current:CodeSnapshot) -> some View {
        let paths = (current.entries.map(\.path) + (current.delta?.removed ?? [])).filter {
            (!changedOnly || current.changes[$0] != nil) && (query.isEmpty || $0.localizedCaseInsensitiveContains(query))
        }
        return Section {
            ForEach(paths,id:\.self) { path in
                Button { open = CodeSelection(path:path,creating:false) } label:{
                    HStack {
                        Image(systemName:"doc.text").foregroundStyle(OmniTheme.neonCyan)
                        Text(path).font(.system(.footnote,design:.monospaced)).foregroundStyle(.primary)
                        Spacer()
                        if let sign = current.changes[path] {
                            Text(sign).bold().foregroundColor(sign == "−" ? .red : .green)
                        }
                        Image(systemName:"chevron.right").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        } header:{ Text("\(name) · \(paths.count) файлов") }
        footer:{ Text("Сравнение с предыдущей версией. Удалённые пути перечислены в OMNI-DELETIONS.txt в архиве изменений.") }
    }

    private func save(path:String?,text:String?,create:Bool) {
        guard let owner, !saving else { return }
        let base = versions.first?.id
        let data = snapshot?.all ?? []
        saving = true
        Task {
            defer { saving = false }
            do {
                let file = try await Task.detached(priority:.userInitiated) {
                    var items = data
                    if let path { items = try OmniCode.replacing(data,path:path,content:text,create:create) }
                    return try OmniCode.artifact(items)
                }.value
                let summary = path.map { (text == nil ? "Удалён файл " : "Сохранён файл ") + $0 } ?? "Восстановлена версия проекта."
                try app.commitCode(file,summary:summary,chat:owner,base:base,group:project)
                query = ""
                reload(app.currentMessages.last?.id)
            } catch { failure = error.localizedDescription }
        }
    }
}

private struct CodeEditor:View {
    @Environment(\.dismiss) private var dismiss
    let path:String
    let creating:Bool
    let snapshot:CodeSnapshot?
    let editable:Bool
    let save:(String,String?)->Void
    @State private var draft = ""
    @State private var newName = ""
    @State private var original:String?
    @State private var comparison:String?
    @State private var tab = 0
    @State private var ready = false
    @State private var confirmDelete = false
    private var current:OmniCode.Entry? { snapshot?.entries.first { $0.path == path } }
    private var old:OmniCode.Entry? { snapshot?.previous.first { $0.path == path } }
    private var canEdit:Bool { editable && original != nil && ProjectArchive.source(path) }
    var body: some View {
        NavigationStack {
            VStack(spacing:12) {
                if creating {
                    TextField("Путь, например src/main.js",text:$newName)
                        .autocorrectionDisabled().textInputAutocapitalization(.never).textFieldStyle(.roundedBorder)
                } else {
                    Picker("Файл",selection:$tab) {
                        Text("Код").tag(0)
                        if comparison != nil { Text("Изменения").tag(1) }
                        if canEdit { Text("Править").tag(2) }
                    }.pickerStyle(.segmented)
                    HStack {
                        if let file = current ?? old {
                            CodeSaveButton(name:path,title:"Сохранить как файл") { file.data }
                        }
                        Spacer()
                        if let snap = snapshot, current != nil { CodeRunButton(entries:snap.entries,path:path) }
                    }.font(.caption)
                }
                if creating || tab == 2 {
                    TextEditor(text:$draft).font(.system(.footnote,design:.monospaced))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .scrollContentBackground(.hidden).background(Color.black)
                } else if !ready { ProgressView().frame(maxHeight:.infinity) }
                else if let value = tab == 1 ? comparison : original {
                    ScrollView([.horizontal,.vertical]) {
                        CodeText(source:value,delta:tab == 1).padding(10)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                } else {
                    ContentUnavailableView(current == nil ? "Файл удалён" : "Нет текстового просмотра",systemImage:"doc")
                }
                if canEdit && tab == 2 {
                    Button("Удалить файл",role:.destructive) { confirmDelete = true }
                }
            }
            .padding(.horizontal)
            .navigationTitle(creating ? "Новый файл" : (path as NSString).lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Закрыть") { dismiss() } }
                if creating || tab == 2 {
                    ToolbarItem(placement:.confirmationAction) {
                        Button("Сохранить") { save(creating ? newName : path,draft) }
                            .disabled(creating ? newName.isEmpty : draft == original)
                    }
                }
            }
            .confirmationDialog("Удалить \(path) в новой версии?",isPresented:$confirmDelete) {
                Button("Удалить",role:.destructive) { save(path,nil) }
            }
            .task {
                guard !creating, !ready else { return }
                let a = old, b = current, compare = snapshot?.changes[path] != nil
                let result = await Task.detached(priority:.userInitiated) { () -> (String?,String?) in
                    let before = a.flatMap(OmniCode.text), after = b.flatMap(OmniCode.text)
                    guard compare, before != nil || after != nil else { return (after,nil) }
                    return (after,OmniCode.diff(before ?? "",after ?? ""))
                }.value
                original = result.0
                draft = result.0 ?? ""
                comparison = result.1
                if b == nil && comparison != nil { tab = 1 }
                ready = true
            }
        }
        .interactiveDismissDisabled(creating ? !draft.isEmpty : tab == 2 && draft != original)
        .preferredColorScheme(.dark)
    }
}

struct CodeText:View {
    let source:String
    var delta = false
    @State private var rendered:AttributedString?
    var body:some View {
        Group {
            if let rendered { Text(rendered) }
            else { Text(verbatim:String(source.prefix(120_000))) }
        }
        .font(.system(.caption,design:.monospaced))
        .foregroundStyle(.white).textSelection(.enabled)
        .task(id:source) {
            rendered = nil
            let code = source, isDiff = delta
            let result = await Task.detached(priority:.utility) { Self.highlight(code,diff:isDiff) }.value
            if !Task.isCancelled { rendered = result }
        }
    }

    nonisolated private static func highlight(_ code:String,diff:Bool) -> AttributedString {
        let snippet = String(code.prefix(120_000))
        let string = snippet + (code.endIndex == code.prefix(120_000).endIndex ? "" : "\n… Просмотр сокращён. Сохранение доступно целиком.")
        let result = NSMutableAttributedString(string:string)
        let pattern = diff ? #"(?m)^([+-]) .*"# : #"(?m)//[^\n]*|^\s*#[^\n]*|"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|\b(?:func|var|let|import|class|struct|return|throws|try|await|async|enum|case|if|else|guard|switch|new|in|for|while|def|from|const|export|function|public|private|static|true|false|nil|null|self|void|int|bool)\b|\b\d+(?:\.\d+)?\b|</?[a-zA-Z][\w-]*"#
        if let rx = try? NSRegularExpression(pattern:pattern) {
            let ns = string as NSString
            for match in rx.matches(in:string,range:NSRange(location:0,length:ns.length)) {
                let t = ns.substring(with:match.range)
                let color:UIColor
                if diff { color = t.hasPrefix("+") ? .systemGreen : .systemRed }
                else if t.hasPrefix("//") || t.trimmingCharacters(in:.whitespaces).hasPrefix("#") { color = .systemGray }
                else if t.hasPrefix("\"") || t.hasPrefix("'") { color = .systemOrange }
                else if t.first?.isNumber == true { color = .systemMint }
                else { color = .systemCyan }
                result.addAttribute(.foregroundColor,value:color,range:match.range)
            }
        }
        return (try? AttributedString(result,including:\.uiKit)) ?? AttributedString(string)
    }
}

