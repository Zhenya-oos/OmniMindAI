import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
#if canImport(Compression)
import Compression
#elseif canImport(CZlib)
import CZlib
#endif
#if canImport(PDFKit)
import PDFKit
#endif

enum DocumentInput {
    static let maxText = 120_000
    static func problem(_ description: String) -> NSError {
        NSError(domain: "DocumentInput", code: 422, userInfo: [NSLocalizedDescriptionKey: description])
    }
    static func checked(_ input: String) throws -> String {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw problem("Не найден читаемый текст. Для скана воспользуйтесь распознаванием текста.")
        }
        guard input.count <= maxText else { throw problem("Документ длиннее 120 000 символов. Прикрепите нужный раздел отдельно.") }
        return input
    }
    static func text(_ data: Data, ext: String) throws -> String {
        if ["docx","xlsx","pptx"].contains(ext) {
            return try checked(OfficeArchive(bytes: data).extract(ext))
        }
        guard !["doc","xls","ppt","zip","rtf","pages","numbers","key"].contains(ext),
              !data.starts(with: [80,75,3,4]), !data.contains(0),
              let str = String(data:data,encoding:.utf8) else {
            throw problem("Этот формат не поддерживается. Используйте PDF, DOCX, XLSX, PPTX или текст UTF-8.")
        }
        return try checked(str)
    }
    #if canImport(PDFKit)
    static func pdfText(_ data: Data) -> String? {
        guard let pdf = PDFDocument(data:data), !pdf.isLocked, pdf.pageCount > 0 else { return nil }
        var result = ""
        for i in 0..<pdf.pageCount {
            guard let page = pdf.page(at:i)?.string, !page.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            result += page + "\n"
            if result.utf8.count > 4 * maxText { return nil }
        }
        return try? checked(result)
    }
    #endif

    static func excerpt(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let marker = "\n[… пропущена середина документа …]\n"
        let size = max(0, limit - marker.count)
        return String(text.prefix(size - size/2)) + marker + String(text.suffix(size/2))
    }
}

// Read only the XML members required for text extraction. Nothing is unpacked to disk.
private struct OfficeArchive {
    let bytes: Data
    private var invalid: NSError { DocumentInput.problem("Не удалось прочитать документ Office. Проверьте формат и отсутствие пароля.") }
    private func number(_ pos: Int, _ count: Int) throws -> Int {
        guard pos >= 0, pos + count <= bytes.count else { throw invalid }
        var result = 0
        for n in 0..<count { result |= Int(bytes[pos+n]) << (8*n) }
        return result
    }
    func extract(_ ext: String) throws -> String {
        guard bytes.count >= 22 else { throw invalid }
        var cursor = bytes.count - 22
        while cursor >= max(0, bytes.count - 65_557) {
            if try number(cursor,4) == 0x06054b50 { break }
            cursor -= 1
        }
        guard cursor >= 0, try number(cursor,4) == 0x06054b50 else { throw invalid }
        let count = try number(cursor+10,2)
        guard count <= 4096 else { throw invalid }
        var offset = try number(cursor+16,4)
        var parts = [String:Int]()
        for _ in 0..<count {
            guard try number(offset,4) == 0x02014b50 else { throw invalid }
            let size = try number(offset+28,2)
            let start = offset + 46
            guard start + size <= bytes.count else { throw invalid }
            let name = String(decoding: bytes[start..<(start+size)], as: UTF8.self)
            let wanted = (ext == "docx" && name == "word/document.xml")
                || (ext == "pptx" && name.range(of: #"^ppt/slides/slide[0-9]+\.xml$"#,options:.regularExpression) != nil)
                || (ext == "xlsx" && (name == "xl/sharedStrings.xml" || name.range(of:#"^xl/worksheets/sheet[0-9]+\.xml$"#,options:.regularExpression) != nil))
            if wanted { parts[name] = offset }
            offset = try start + size + number(offset+30,2) + number(offset+32,2)
        }
        var budget = 32 * 1024 * 1024
        var strings = [String]()
        var result = ""
        for name in parts.keys.sorted(by: { $0.compare($1,options:.numeric) == .orderedAscending }) {
            guard let entry = parts[name] else { continue }
            let amount = try number(entry+24,4)
            budget -= amount
            guard amount > 0, budget >= 0 else { throw invalid }
            let data = try unpack(entry,amount:amount)
            let parser = XMLParser(data:data)
            parser.shouldProcessNamespaces = true
            parser.shouldResolveExternalEntities = false
            let reader = OfficeXML(shared: strings, list: name == "xl/sharedStrings.xml")
            parser.delegate = reader
            guard parser.parse(), !reader.failed else { throw invalid }
            if reader.list { strings = reader.strings }
            else if !reader.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if ext != "docx" { result += "\n" + (name as NSString).lastPathComponent + "\n" }
                result += reader.text
                guard result.utf8.count <= 4 * DocumentInput.maxText else {
                    throw DocumentInput.problem("Документ слишком длинный. Прикрепите нужный раздел отдельно.")
                }
            }
        }
        guard !parts.isEmpty else { throw invalid }
        return result
    }
    private func unpack(_ entry: Int, amount: Int) throws -> Data {
        let local = try number(entry+42,4)
        guard try number(local,4) == 0x04034b50, try number(entry+8,2) & 1 == 0 else { throw invalid }
        let start = try local + 30 + number(local+26,2) + number(local+28,2)
        let end = try start + number(entry+20,4)
        guard start < end, end <= bytes.count else { throw invalid }
        let method = try number(entry+10,2)
        if method == 0 && end-start == amount { return bytes.subdata(in:start..<end) }
        guard method == 8 else { throw invalid }
        var output = Data(count:amount+1)
        let written = output.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) -> Int in
            bytes.withUnsafeBytes { (src: UnsafeRawBufferPointer) -> Int in
                let base = src.bindMemory(to:UInt8.self).baseAddress!.advanced(by:start)
                let buffer = dst.bindMemory(to:UInt8.self).baseAddress!
                #if canImport(Compression)
                return compression_decode_buffer(buffer,amount+1,base,end-start,nil,COMPRESSION_ZLIB)
                #elseif canImport(CZlib)
                var s = z_stream()
                guard inflateInit2_(&s,-15,ZLIB_VERSION,Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return -1 }
                defer { inflateEnd(&s) }
                s.next_in = UnsafeMutablePointer(mutating:base)
                s.avail_in = UInt32(end-start)
                s.next_out = buffer
                s.avail_out = UInt32(amount+1)
                return inflate(&s,Z_FINISH) == Z_STREAM_END ? Int(s.total_out) : -1
                #else
                return -1
                #endif
            }
        }
        guard written == amount else { throw invalid }
        output.removeLast()
        return output
    }
}

private final class OfficeXML: NSObject, XMLParserDelegate {
    let shared: [String]
    let list: Bool
    var strings = [String]()
    var text = ""
    var failed = false
    private var cellType = "", cell = "", item = "", tag = ""
    private var inCell = false
    private var total = 0
    init(shared: [String], list: Bool) { self.shared = shared; self.list = list }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes attr: [String:String] = [:]) {
        tag = name
        if name == "c" { inCell = true; cellType = attr["t"] ?? ""; cell = "" }
        if name == "si" { item = "" }
        if name == "tab" { text += "\t" }
        if name == "br" { text += "\n" }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard tag == "t" || tag == "v" else { return }
        total += string.utf8.count
        if total > 4_000_000 { failed = true; parser.abortParsing(); return }
        if list { item += string }
        else if inCell { cell += string }
        else { text += string }
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        tag = ""
        if name == "si" { strings.append(item) }
        if name == "c" {
            inCell = false
            if cellType == "s" {
                guard let n = Int(cell), shared.indices.contains(n) else { failed = true; parser.abortParsing(); return }
                cell = shared[n]
            }
            text += cell + "\t"
        }
        if name == "p" || name == "row" || name == "tr" { text += "\n" }
        if text.utf8.count > 4 * DocumentInput.maxText { failed = true; parser.abortParsing() }
    }
}
