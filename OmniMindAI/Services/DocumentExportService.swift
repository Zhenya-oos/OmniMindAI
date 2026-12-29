import Foundation
import UIKit

// MARK: - Нативный показ системного окна «Поделиться» поверх SwiftUI
@MainActor
enum NativeShareSheet {
    static func present(url: URL, delaySeconds: Double = 0.0) {
        let launch = {
            guard let presenter = topMostViewController() else { return }
            let activityVC = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let popover = activityVC.popoverPresentationController {
                popover.sourceView = presenter.view
                popover.sourceRect = CGRect(
                    x: presenter.view.bounds.midX,
                    y: presenter.view.bounds.midY,
                    width: 0,
                    height: 0
                )
                popover.permittedArrowDirections = []
            }
            presenter.present(activityVC, animated: true)
        }
        
        if delaySeconds > 0 {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
                launch()
            }
        } else {
            launch()
        }
    }
    
    private static func topMostViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let keyWindow = activeScene?.windows.first(where: { $0.isKeyWindow }) ?? activeScene?.windows.first
        
        guard var current = keyWindow?.rootViewController else { return nil }
        while let presented = current.presentedViewController, !presented.isBeingDismissed {
            current = presented
        }
        return current
    }
}

// MARK: - Нативный генератор .docx, .xlsx и .pdf (ECMA-376)
final class DocumentExportService {
    static let shared = DocumentExportService()
    private init() {}
    
    // Собираем базовый URI программно, чтобы при копировании кода редакторы никогда не превращали его в Markdown-ссылки
    private static let openXMLRoot = "http" + "://" + "schemas.openxmlformats.org"
    
    static func hasExportContent(_ reply: String) -> Bool {
        let t = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.hasPrefix("⚠️"), t != "…", t != "...", t != "Модель вернула пустой ответ." else { return false }
        if t.count <= 220, !t.contains("\n") {
            if t.range(of: #"(?i)^(?:готово|done|готов)[.! ]*$|^(?:(?:готово|done)[!. ]+\s*)?(?:файл|документ|file|document)\b.*(?:создан|готов|скачива|created|ready)"#,options:.regularExpression) != nil { return false }
        }
        return true
    }

    static func detectRequestedFormat(in prompt: String) -> ExportFileFormat? {
        let lower = prompt.lowercased()
        if ChatToolPolicy.explanationOrNegative(lower) { return nil }
        let actionTriggers = [
            "создай", "сделай", "сгенерируй", "подготовь", "собери", "оформи",
            "перенеси", "перенести", "переноси", "сохранить", "преобразуй", "convert", "put this", "экспорт", "выгрузи", "сохрани", "запиши", "сформируй", "в виде файла",
            "в формате", "выведи в", "запакуй", "хочу получить файл",
            "create", "generate", "export", "make a", "save as", "build a", "convert to"
        ]
        guard actionTriggers.contains(where: { lower.contains($0) }) || ChatToolPolicy.previousAnswerExport(lower) else { return nil }
        
        if lower.contains("pptx") || lower.contains("powerpoint") || lower.contains("презентаци") || lower.contains("presentation") { return .pptx }
        if lower.contains(".xlsx") || lower.contains("xlsx") || lower.contains("excel") || lower.contains("эксел") || lower.contains("эксель") {
            return .xlsx
        }
        if lower.contains(".docx") || lower.contains("docx") || lower.range(of: #"\bword\b"#, options: .regularExpression) != nil || lower.contains("ворд") {
            return .docx
        }
        if lower.contains(".pdf") || lower.contains("pdf") || lower.contains("пдф") {
            return .pdf
        }
        return nil
    }
    
    static func systemPromptHint(for format: ExportFileFormat) -> String {
        switch format {
        case .pptx:
            return "Создай презентацию: # общий заголовок, ## заголовок каждого слайда, далее короткие тезисы. Приложение преобразует Markdown в настоящий PPTX."
        case .xlsx:
            return """
            ВАЖНО: В приложение OmniMind AI встроен нативный компилятор офисных файлов (.xlsx, .docx, .pdf).
            ЗАПРЕЩЕНО писать, что ты «не умеешь создавать файлы», «не можешь сгенерировать .xlsx» или «не можешь нарисовать кнопку скачать».
            Если доступен инструмент create_office_file — вызови его с форматом "xlsx". В текстовом ответе начни с короткого заголовка `# Название таблицы` и дай чёткую Markdown-таблицу (`| Колонка 1 | Колонка 2 | ...`) с заполненными строками.
            """
        case .docx:
            return """
            ВАЖНО: В приложение OmniMind AI встроен нативный компилятор офисных файлов (.docx, .xlsx, .pdf).
            ЗАПРЕЩЕНО писать, что ты «не умеешь создавать файлы», «не можешь сделать .docx» или «не можешь сделать кнопку скачать».
            Если доступен инструмент create_office_file — вызови его с форматом "docx". Оформи содержимое структурированно в Markdown: `# Заголовок`, разделы `##`, списки и при необходимости таблицы.
            """
        case .pdf:
            return """
            ВАЖНО: В приложение OmniMind AI встроен нативный компилятор офисных файлов (.pdf, .docx, .xlsx).
            ЗАПРЕЩЕНО писать, что ты «не умеешь создавать файлы» или «не можешь сгенерировать PDF».
            Если доступен инструмент create_office_file — вызови его с форматом "pdf". Оформи содержимое аккуратно в Markdown: `# Заголовок`, разделы `##`, списки и таблицы.
            """
        }
    }
    
    func exportAsync(markdown: String, format: ExportFileFormat, suggestedTitle: String? = nil) async throws -> GeneratedDocument {
        try await Task.detached(priority: .userInitiated) {
            try self.export(markdown: markdown, format: format, suggestedTitle: suggestedTitle)
        }.value
    }

    func export(
        markdown: String,
        format: ExportFileFormat,
        suggestedTitle: String? = nil
    ) throws -> GeneratedDocument {
        let blocks = parseMarkdownBlocks(markdown)
        let title = resolveDocumentTitle(blocks: blocks, suggested: suggestedTitle)
        let safeBaseName = sanitizeFileName(title)
        let timestampSuffix = UUID().uuidString.lowercased()
        let fileName = "\(safeBaseName)_\(timestampSuffix).\(format.fileExtension)"
        let targetURL = GeneratedDocument.documentsDirectory.appendingPathComponent(fileName)
        
        let data: Data
        switch format {
        case .pdf:
            data = buildPDFData(title: title, blocks: blocks)
        case .docx:
            data = buildDOCXData(title: title, blocks: blocks)
        case .xlsx:
            data = buildXLSXData(title: title, blocks: blocks)
        case .pptx:
            data = buildPPTXData(title: title, blocks: blocks)
        }
        
        try data.write(to: targetURL, options: .atomic)
        
        return GeneratedDocument(
            fileName: fileName,
            displayTitle: title,
            format: format,
            sizeBytes: Int64(data.count)
        )
    }
    
    // MARK: - Парсер Markdown
    private enum DocBlock {
        case heading(level: Int, text: String)
        case paragraph(text: String)
        case bullet(text: String)
        case code(language: String, text: String)
        case table(headers: [String], rows: [[String]])
        case divider
    }
    
    private func parseMarkdownBlocks(_ raw: String) -> [DocBlock] {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        
        var blocks: [DocBlock] = []
        var paragraphBuffer: [String] = []
        var tableBuffer: [String] = []
        var codeBuffer: [String] = []
        var codeLang = ""
        var insideCode = false
        
        func flushParagraph() {
            let joined = paragraphBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(text: stripInlineMarkdown(joined)))
            }
            paragraphBuffer.removeAll()
        }
        
        func flushTable() {
            if let parsed = parseNormalizedTable(tableBuffer) {
                blocks.append(.table(headers: parsed.headers, rows: parsed.rows))
            } else {
                paragraphBuffer.append(contentsOf: tableBuffer)
                flushParagraph()
            }
            tableBuffer.removeAll()
        }
        
        func flushCode() {
            blocks.append(.code(language: codeLang, text: codeBuffer.joined(separator: "\n")))
            codeBuffer.removeAll()
            codeLang = ""
        }
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            
            if trimmed.hasPrefix("```") {
                if insideCode {
                    insideCode = false
                    flushCode()
                } else {
                    if !tableBuffer.isEmpty { flushTable() }
                    if !paragraphBuffer.isEmpty { flushParagraph() }
                    insideCode = true
                    codeLang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                }
                continue
            }
            
            if insideCode {
                codeBuffer.append(line)
                continue
            }
            
            let pipeCount = countUnescapedPipes(in: trimmed)
            let looksLikeTableStart = trimmed.hasPrefix("|") && pipeCount >= 2
            
            if !tableBuffer.isEmpty {
                if looksLikeTableStart {
                    tableBuffer.append(trimmed)
                    continue
                } else if !trimmed.isEmpty,
                          !trimmed.hasPrefix("#"),
                          let last = tableBuffer.last,
                          !last.hasSuffix("|") {
                    tableBuffer[tableBuffer.count - 1] = last + "<br>" + trimmed
                    continue
                } else {
                    flushTable()
                }
            } else if looksLikeTableStart {
                if !paragraphBuffer.isEmpty { flushParagraph() }
                tableBuffer.append(trimmed)
                continue
            }
            
            if trimmed.isEmpty {
                if !paragraphBuffer.isEmpty { flushParagraph() }
                continue
            }
            
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                if !paragraphBuffer.isEmpty { flushParagraph() }
                blocks.append(.divider)
                continue
            }
            
            if trimmed.hasPrefix("### ") {
                if !paragraphBuffer.isEmpty { flushParagraph() }
                blocks.append(.heading(level: 3, text: stripInlineMarkdown(String(trimmed.dropFirst(4)))))
                continue
            } else if trimmed.hasPrefix("## ") {
                if !paragraphBuffer.isEmpty { flushParagraph() }
                blocks.append(.heading(level: 2, text: stripInlineMarkdown(String(trimmed.dropFirst(3)))))
                continue
            } else if trimmed.hasPrefix("# ") {
                if !paragraphBuffer.isEmpty { flushParagraph() }
                blocks.append(.heading(level: 1, text: stripInlineMarkdown(String(trimmed.dropFirst(2)))))
                continue
            }
            
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                if !paragraphBuffer.isEmpty { flushParagraph() }
                blocks.append(.bullet(text: stripInlineMarkdown(String(trimmed.dropFirst(2)))))
                continue
            }
            
            paragraphBuffer.append(trimmed)
        }
        
        if insideCode { flushCode() }
        if !tableBuffer.isEmpty { flushTable() }
        if !paragraphBuffer.isEmpty { flushParagraph() }
        
        return blocks
    }
    
    private func countUnescapedPipes(in line: String) -> Int {
        var count = 0
        var prevBackslash = false
        for ch in line {
            if ch == "|" && !prevBackslash { count += 1 }
            prevBackslash = (ch == "\\")
        }
        return count
    }
    
    private func splitTableRow(_ row: String) -> [String] {
        var working = row.trimmingCharacters(in: .whitespaces)
        if working.hasPrefix("|") { working.removeFirst() }
        if working.hasSuffix("|") && !working.hasSuffix("\\|") { working.removeLast() }
        
        var cells: [String] = []
        var current = ""
        var prevBackslash = false
        for ch in working {
            if ch == "|" && !prevBackslash {
                cells.append(cleanCellText(current))
                current = ""
            } else {
                if prevBackslash && ch == "|" {
                    if current.last == "\\" { current.removeLast() }
                }
                current.append(ch)
            }
            prevBackslash = (ch == "\\")
        }
        cells.append(cleanCellText(current))
        return cells
    }
    
    private func cleanCellText(_ raw: String) -> String {
        let withBreaks = raw.replacingOccurrences(
            of: #"<br\s*/?>"#,
            with: "\n",
            options: [.regularExpression, .caseInsensitive]
        )
        return stripInlineMarkdown(withBreaks).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private func parseNormalizedTable(_ lines: [String]) -> (headers: [String], rows: [[String]])? {
        guard lines.count >= 3 else { return nil }
        let headers = splitTableRow(lines[0])
        guard !headers.isEmpty else { return nil }
        
        let sep = splitTableRow(lines[1])
        let isSeparator = !sep.isEmpty && sep.allSatisfy { cell in
            let stripped = cell.replacingOccurrences(of: ":", with: "")
                .replacingOccurrences(of: "-", with: "")
                .trimmingCharacters(in: .whitespaces)
            return stripped.isEmpty && cell.contains("-")
        }
        guard isSeparator else { return nil }
        
        var rows: [[String]] = []
        for idx in 2..<lines.count {
            let cells = splitTableRow(lines[idx])
            if !cells.isEmpty {
                rows.append(cells)
            }
        }
        return rows.isEmpty ? nil : (headers, rows)
    }
    
    private func stripInlineMarkdown(_ text: String) -> String {
        return MathMarkup.split(text).map { part -> String in
            switch part {
            case .formula(let formula, let display): return (display ? "$$" : "$") + formula + (display ? "$$" : "$")
            case .text(let prose): return stripProseMarkdown(prose)
            }
        }.joined()
    }
    private func stripProseMarkdown(_ text: String) -> String {
        if text.contains("\u{60}") {
            return text.components(separatedBy: "\u{60}").enumerated().map { index, piece in
                index.isMultiple(of: 2) ? stripProseMarkdown(piece) : piece
            }.joined()
        }
        var result = text
        result = result.replacingOccurrences(of: "**", with: "")
        result = result.replacingOccurrences(of: "__", with: "")
        result = result.replacingOccurrences(of: "`", with: "")
        result = result.replacingOccurrences(
            of: #"\[([^\]]+)\]\(([^)]+)\)"#,
            with: "$1 ($2)",
            options: .regularExpression
        )
        return result
    }
    
    private func resolveDocumentTitle(blocks: [DocBlock], suggested: String?) -> String {
        if let suggested = suggested?.trimmingCharacters(in: .whitespacesAndNewlines), !suggested.isEmpty {
            return trimAtWordBoundary(suggested, maxChars: 56)
        }
        for block in blocks {
            if case .heading(_, let text) = block, !text.isEmpty {
                return trimAtWordBoundary(text, maxChars: 56)
            }
        }
        for block in blocks {
            if case .paragraph(let text) = block, !text.isEmpty {
                let firstLine = text.components(separatedBy: .newlines).first ?? text
                return trimAtWordBoundary(firstLine, maxChars: 48)
            }
        }
        return "OmniMind Документ"
    }
    
    private func trimAtWordBoundary(_ text: String, maxChars: Int) -> String {
        let cleaned = text
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count > maxChars else { return cleaned }
        let words = cleaned.split(separator: " ")
        var acc = ""
        for word in words {
            let candidate = acc.isEmpty ? String(word) : "\(acc) \(word)"
            if candidate.count > maxChars {
                break
            }
            acc = candidate
        }
        return acc.isEmpty ? String(cleaned.prefix(maxChars)) : acc
    }
    
    // Чистое имя файла по границе слов (без обрывов вроде -пр_4030.docx)
    private func sanitizeFileName(_ raw: String) -> String {
        let normalized = raw
            .replacingOccurrences(of: #"[^\p{L}\p{N}\s]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        let words = normalized.split(separator: " ").map(String.init)
        var selected: [String] = []
        var totalLength = 0
        let maxLen = 36
        
        for word in words {
            let addLen = selected.isEmpty ? word.count : word.count + 1
            if totalLength + addLen > maxLen {
                if selected.isEmpty {
                    selected.append(String(word.prefix(maxLen)))
                }
                break
            }
            selected.append(word)
            totalLength += addLen
        }
        
        let joined = selected.joined(separator: "_")
            .trimmingCharacters(in: CharacterSet(charactersIn: "_- "))
        return joined.isEmpty ? "OmniMind_Document" : joined
    }
    
    // MARK: - 1. Сборка многостраничного PDF (A4)
    private func buildPDFData(title: String, blocks: [DocBlock]) -> Data {
        let pageRect = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        let margin: CGFloat = 44
        let contentWidth = pageRect.width - margin * 2
        let bottomLimit = pageRect.height - margin - 20
        
        let meta: [String: Any] = [
            kCGPDFContextCreator as String: "OmniMind AI",
            kCGPDFContextTitle as String: title
        ]
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = meta
        
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)
        
        return renderer.pdfData { ctx in
            var currentY: CGFloat = margin
            var pageNumber = 0
            
            func startNewPage() {
                ctx.beginPage()
                pageNumber += 1
                currentY = margin
                
                let footerAttr: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 8.5),
                    .foregroundColor: UIColor.gray
                ]
                let footerText = "OmniMind AI • Стр. \(pageNumber)"
                let footerSize = (footerText as NSString).size(withAttributes: footerAttr)
                (footerText as NSString).draw(
                    at: CGPoint(x: pageRect.width - margin - footerSize.width, y: pageRect.height - margin + 2),
                    withAttributes: footerAttr
                )
            }
            
            func ensureSpace(_ needed: CGFloat) {
                if currentY + needed > bottomLimit {
                    startNewPage()
                }
            }
            
            startNewPage()
            
            let bodyParagraphStyle = NSMutableParagraphStyle()
            bodyParagraphStyle.lineSpacing = 3.5
            
            for block in blocks {
                switch block {
                case .heading(let level, let text):
                    let fontSize: CGFloat = level == 1 ? 18 : (level == 2 ? 14.5 : 12.5)
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.boldSystemFont(ofSize: fontSize),
                        .foregroundColor: UIColor(red: 0.1, green: 0.14, blue: 0.22, alpha: 1.0),
                        .paragraphStyle: bodyParagraphStyle
                    ]
                    let rect = (text as NSString).boundingRect(
                        with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
                        options: [.usesLineFragmentOrigin, .usesFontLeading],
                        attributes: attrs,
                        context: nil
                    )
                    let topPad: CGFloat = currentY == margin ? 0 : (level == 1 ? 10 : 8)
                    ensureSpace(topPad + ceil(rect.height) + 8)
                    currentY += topPad
                    (text as NSString).draw(
                        in: CGRect(x: margin, y: currentY, width: contentWidth, height: ceil(rect.height) + 4),
                        withAttributes: attrs
                    )
                    currentY += ceil(rect.height) + 6
                    
                case .paragraph(let text):
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 10.8),
                        .foregroundColor: UIColor.black,
                        .paragraphStyle: bodyParagraphStyle
                    ]
                    let lines = text.components(separatedBy: "\n")
                    for line in lines {
                        let rect = (line as NSString).boundingRect(
                            with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: attrs,
                            context: nil
                        )
                        let h = max(ceil(rect.height), 14)
                        ensureSpace(h + 4)
                        (line as NSString).draw(
                            in: CGRect(x: margin, y: currentY, width: contentWidth, height: h + 2),
                            withAttributes: attrs
                        )
                        currentY += h + 3
                    }
                    currentY += 5
                    
                case .bullet(let text):
                    let bulletText = "•  \(text)"
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 10.6),
                        .foregroundColor: UIColor.black,
                        .paragraphStyle: bodyParagraphStyle
                    ]
                    let indent: CGFloat = 10
                    let rect = (bulletText as NSString).boundingRect(
                        with: CGSize(width: contentWidth - indent, height: .greatestFiniteMagnitude),
                        options: [.usesLineFragmentOrigin, .usesFontLeading],
                        attributes: attrs,
                        context: nil
                    )
                    let h = max(ceil(rect.height), 14)
                    ensureSpace(h + 5)
                    (bulletText as NSString).draw(
                        in: CGRect(x: margin + indent, y: currentY, width: contentWidth - indent, height: h + 2),
                        withAttributes: attrs
                    )
                    currentY += h + 4
                    
                case .code(_, let codeText):
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.monospacedSystemFont(ofSize: 9.0, weight: .regular),
                        .foregroundColor: UIColor.darkText
                    ]
                    let codeLines = codeText.components(separatedBy: "\n")
                    let pad: CGFloat = 8
                    for line in codeLines {
                        let rect = (line as NSString).boundingRect(
                            with: CGSize(width: contentWidth - pad * 2, height: .greatestFiniteMagnitude),
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: attrs,
                            context: nil
                        )
                        let h = max(ceil(rect.height), 12)
                        ensureSpace(h + 6)
                        let bg = CGRect(x: margin, y: currentY, width: contentWidth, height: h + 4)
                        UIColor(white: 0.95, alpha: 1.0).setFill()
                        UIBezierPath(rect: bg).fill()
                        (line as NSString).draw(
                            in: CGRect(x: margin + pad, y: currentY + 2, width: contentWidth - pad * 2, height: h + 2),
                            withAttributes: attrs
                        )
                        currentY += h + 4
                    }
                    currentY += 8
                    
                case .divider:
                    ensureSpace(14)
                    currentY += 4
                    UIColor.lightGray.withAlphaComponent(0.6).setStroke()
                    let path = UIBezierPath()
                    path.move(to: CGPoint(x: margin, y: currentY))
                    path.addLine(to: CGPoint(x: pageRect.width - margin, y: currentY))
                    path.lineWidth = 0.7
                    path.stroke()
                    currentY += 10
                    
                case .table(let headers, let rows):
                    let colCount = max(headers.count, rows.map(\.count).max() ?? 1)
                    let colWidth = contentWidth / CGFloat(max(colCount, 1))
                    let cellPadX: CGFloat = 5
                    let cellPadY: CGFloat = 5
                    
                    let headerAttrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.boldSystemFont(ofSize: 9.2),
                        .foregroundColor: UIColor.black
                    ]
                    let cellAttrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 9.0),
                        .foregroundColor: UIColor.black
                    ]
                    
                    func drawRow(_ cells: [String], isHeader: Bool, zebra: Bool) {
                        let attrs = isHeader ? headerAttrs : cellAttrs
                        var maxH: CGFloat = 18
                        for i in 0..<colCount {
                            let val = i < cells.count ? cells[i] : ""
                            let r = (val as NSString).boundingRect(
                                with: CGSize(width: max(colWidth - cellPadX * 2, 20), height: .greatestFiniteMagnitude),
                                options: [.usesLineFragmentOrigin, .usesFontLeading],
                                attributes: attrs,
                                context: nil
                            )
                            maxH = max(maxH, ceil(r.height) + cellPadY * 2)
                        }
                        
                        ensureSpace(maxH + 2)
                        let rowRect = CGRect(x: margin, y: currentY, width: contentWidth, height: maxH)
                        
                        if isHeader {
                            UIColor(red: 0.87, green: 0.92, blue: 0.99, alpha: 1.0).setFill()
                            UIBezierPath(rect: rowRect).fill()
                        } else if zebra {
                            UIColor(white: 0.97, alpha: 1.0).setFill()
                            UIBezierPath(rect: rowRect).fill()
                        }
                        
                        UIColor.gray.withAlphaComponent(0.45).setStroke()
                        let border = UIBezierPath(rect: rowRect)
                        border.lineWidth = 0.6
                        border.stroke()
                        
                        for i in 0..<colCount {
                            let x = margin + CGFloat(i) * colWidth
                            if i > 0 {
                                let sep = UIBezierPath()
                                sep.move(to: CGPoint(x: x, y: currentY))
                                sep.addLine(to: CGPoint(x: x, y: currentY + maxH))
                                sep.lineWidth = 0.5
                                sep.stroke()
                            }
                            let val = i < cells.count ? cells[i] : ""
                            (val as NSString).draw(
                                in: CGRect(x: x + cellPadX, y: currentY + cellPadY, width: max(colWidth - cellPadX * 2, 10), height: maxH - cellPadY),
                                withAttributes: attrs
                            )
                        }
                        currentY += maxH
                    }
                    
                    currentY += 4
                    drawRow(headers, isHeader: true, zebra: false)
                    for (idx, row) in rows.enumerated() {
                        drawRow(row, isHeader: false, zebra: idx % 2 == 1)
                    }
                    currentY += 10
                }
            }
        }
    }
    
    // MARK: - 2. Сборка валидного Word (.docx / строгий ECMA-376 OpenXML)
    private func buildDOCXData(title: String, blocks: [DocBlock]) -> Data {
        let root = Self.openXMLRoot
        let contentTypesNS = "\(root)/package/2006/content-types"
        let relsNS = "\(root)/package/2006/relationships"
        let officeDocRel = "\(root)/officeDocument/2006/relationships/officeDocument"
        let stylesRel = "\(root)/officeDocument/2006/relationships/styles"
        let settingsRel = "\(root)/officeDocument/2006/relationships/settings"
        let wordNS = "\(root)/wordprocessingml/2006/main"
        let rNS = "\(root)/officeDocument/2006/relationships"
        
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="\(contentTypesNS)">
          <Default ContentType="application/vnd.openxmlformats-package.relationships+xml" Extension="rels"/>
          <Default ContentType="application/xml" Extension="xml"/>
          <Override ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml" PartName="/word/document.xml"/>
          <Override ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml" PartName="/word/styles.xml"/>
          <Override ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml" PartName="/word/settings.xml"/>
        </Types>
        """
        
        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="\(relsNS)">
          <Relationship Id="rId1" Target="word/document.xml" Type="\(officeDocRel)"/>
        </Relationships>
        """
        
        let docRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="\(relsNS)">
          <Relationship Id="rId1" Target="styles.xml" Type="\(stylesRel)"/>
          <Relationship Id="rId2" Target="settings.xml" Type="\(settingsRel)"/>
        </Relationships>
        """
        
        let settingsXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:settings xmlns:w="\(wordNS)">
          <w:defaultTabStop w:val="720"/>
        </w:settings>
        """
        
        let stylesXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:styles xmlns:w="\(wordNS)">
          <w:docDefaults>
            <w:rPrDefault>
              <w:rPr>
                <w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri"/>
                <w:sz w:val="22"/>
                <w:szCs w:val="22"/>
              </w:rPr>
            </w:rPrDefault>
            <w:pPrDefault>
              <w:pPr>
                <w:spacing w:after="120" w:line="276" w:lineRule="auto"/>
              </w:pPr>
            </w:pPrDefault>
          </w:docDefaults>
          <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
            <w:name w:val="Normal"/>
            <w:qFormat/>
          </w:style>
          <w:style w:type="paragraph" w:styleId="Heading1">
            <w:name w:val="heading 1"/>
            <w:basedOn w:val="Normal"/>
            <w:qFormat/>
            <w:pPr>
              <w:keepNext/>
              <w:spacing w:before="240" w:after="120"/>
            </w:pPr>
            <w:rPr>
              <w:b/>
              <w:color w:val="1F3A68"/>
              <w:sz w:val="34"/>
              <w:szCs w:val="34"/>
            </w:rPr>
          </w:style>
          <w:style w:type="paragraph" w:styleId="Heading2">
            <w:name w:val="heading 2"/>
            <w:basedOn w:val="Normal"/>
            <w:qFormat/>
            <w:pPr>
              <w:keepNext/>
              <w:spacing w:before="200" w:after="80"/>
            </w:pPr>
            <w:rPr>
              <w:b/>
              <w:color w:val="2B4C7E"/>
              <w:sz w:val="28"/>
              <w:szCs w:val="28"/>
            </w:rPr>
          </w:style>
          <w:style w:type="paragraph" w:styleId="Heading3">
            <w:name w:val="heading 3"/>
            <w:basedOn w:val="Normal"/>
            <w:qFormat/>
            <w:pPr>
              <w:keepNext/>
              <w:spacing w:before="160" w:after="60"/>
            </w:pPr>
            <w:rPr>
              <w:b/>
              <w:sz w:val="24"/>
              <w:szCs w:val="24"/>
            </w:rPr>
          </w:style>
        </w:styles>
        """
        
        var bodyParts: [String] = []
        
        // Строгий порядок CT_RPr: rFonts -> b -> sz -> szCs
        func multilineRuns(_ text: String, bold: Bool = false, mono: Bool = false, sizeHalfPts: Int? = nil) -> String {
            let lines = text.components(separatedBy: "\n")
            var rPrParts: [String] = []
            if mono {
                rPrParts.append("<w:rFonts w:ascii=\"Courier New\" w:hAnsi=\"Courier New\" w:cs=\"Courier New\"/>")
            }
            if bold {
                rPrParts.append("<w:b/>")
            }
            if let sz = sizeHalfPts {
                rPrParts.append("<w:sz w:val=\"\(sz)\"/>")
                rPrParts.append("<w:szCs w:val=\"\(sz)\"/>")
            }
            let rPr = rPrParts.isEmpty ? "" : "<w:rPr>\(rPrParts.joined())</w:rPr>"
            
            var runs = "<w:r>\(rPr)"
            for (idx, line) in lines.enumerated() {
                if idx > 0 { runs += "<w:br/>" }
                runs += "<w:t xml:space=\"preserve\">\(xmlEscape(line))</w:t>"
            }
            runs += "</w:r>"
            return runs
        }
        
        for block in blocks {
            switch block {
            case .heading(let level, let text):
                let styleId = level == 1 ? "Heading1" : (level == 2 ? "Heading2" : "Heading3")
                bodyParts.append("<w:p><w:pPr><w:pStyle w:val=\"\(styleId)\"/></w:pPr>\(multilineRuns(text))</w:p>")
                
            case .paragraph(let text):
                bodyParts.append("<w:p><w:pPr><w:spacing w:after=\"120\"/></w:pPr>\(multilineRuns(text))</w:p>")
                
            case .bullet(let text):
                // ECMA-376: w:spacing перед w:ind
                bodyParts.append("<w:p><w:pPr><w:spacing w:after=\"80\"/><w:ind w:left=\"360\"/></w:pPr>\(multilineRuns("•  " + text))</w:p>")
                
            case .code(_, let text):
                // ECMA-376: w:shd перед w:spacing
                bodyParts.append("<w:p><w:pPr><w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"F3F4F6\"/><w:spacing w:before=\"80\" w:after=\"120\"/></w:pPr>\(multilineRuns(text, mono: true, sizeHalfPts: 19))</w:p>")
                
            case .divider:
                bodyParts.append("<w:p><w:pPr><w:pBdr><w:bottom w:val=\"single\" w:sz=\"6\" w:space=\"1\" w:color=\"CCCCCC\"/></w:pBdr></w:pPr></w:p>")
                
            case .table(let headers, let rows):
                let colCount = max(headers.count, rows.map(\.count).max() ?? 1)
                let safeCols = max(colCount, 1)
                let colTwips = max(9000 / safeCols, 1000)
                let totalTableTwips = colTwips * safeCols
                
                var tbl = """
                <w:tbl>
                  <w:tblPr>
                    <w:tblW w:w="\(totalTableTwips)" w:type="dxa"/>
                    <w:tblBorders>
                      <w:top w:val="single" w:sz="4" w:space="0" w:color="BDBDBD"/>
                      <w:left w:val="single" w:sz="4" w:space="0" w:color="BDBDBD"/>
                      <w:bottom w:val="single" w:sz="4" w:space="0" w:color="BDBDBD"/>
                      <w:right w:val="single" w:sz="4" w:space="0" w:color="BDBDBD"/>
                      <w:insideH w:val="single" w:sz="4" w:space="0" w:color="D0D0D0"/>
                      <w:insideV w:val="single" w:sz="4" w:space="0" w:color="D0D0D0"/>
                    </w:tblBorders>
                    <w:tblCellMar>
                      <w:top w:w="80" w:type="dxa"/>
                      <w:left w:w="100" w:type="dxa"/>
                      <w:bottom w:w="80" w:type="dxa"/>
                      <w:right w:w="100" w:type="dxa"/>
                    </w:tblCellMar>
                  </w:tblPr>
                  <w:tblGrid>\(String(repeating: "<w:gridCol w:w=\"\(colTwips)\"/>", count: safeCols))</w:tblGrid>
                """
                
                func makeWordRow(_ cells: [String], isHeader: Bool) -> String {
                    let shd = isHeader ? "<w:shd w:val=\"clear\" w:color=\"auto\" w:fill=\"DCEBFF\"/>" : ""
                    let trPr = isHeader ? "<w:trPr><w:tblHeader/></w:trPr>" : ""
                    var tr = "<w:tr>\(trPr)"
                    for i in 0..<safeCols {
                        let val = i < cells.count ? cells[i] : ""
                        let cellParagraph = "<w:p><w:pPr><w:spacing w:after=\"0\"/></w:pPr>\(multilineRuns(val, bold: isHeader, sizeHalfPts: 20))</w:p>"
                        tr += "<w:tc><w:tcPr><w:tcW w:w=\"\(colTwips)\" w:type=\"dxa\"/>\(shd)</w:tcPr>\(cellParagraph)</w:tc>"
                    }
                    tr += "</w:tr>"
                    return tr
                }
                
                tbl += makeWordRow(headers, isHeader: true)
                for row in rows {
                    tbl += makeWordRow(row, isHeader: false)
                }
                tbl += "</w:tbl><w:p/>"
                bodyParts.append(tbl)
            }
        }
        
        if bodyParts.isEmpty {
            bodyParts.append("<w:p><w:r><w:t xml:space=\"preserve\">\(xmlEscape(title))</w:t></w:r></w:p>")
        }
        
        let documentXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="\(wordNS)" xmlns:r="\(rNS)">
          <w:body>
            \(bodyParts.joined(separator: "\n"))
            <w:sectPr>
              <w:pgSz w:w="11906" w:h="16838"/>
              <w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="708" w:footer="708" w:gutter="0"/>
            </w:sectPr>
          </w:body>
        </w:document>
        """
        
        return MinimalZipWriter.buildArchive(entries: [
            ("[Content_Types].xml", Data(contentTypes.utf8)),
            ("_rels/.rels", Data(rootRels.utf8)),
            ("word/_rels/document.xml.rels", Data(docRels.utf8)),
            ("word/settings.xml", Data(settingsXML.utf8)),
            ("word/styles.xml", Data(stylesXML.utf8)),
            ("word/document.xml", Data(documentXML.utf8))
        ])
    }
    
    // MARK: - 3. Сборка настоящего Excel (.xlsx / OOXML)
    private func buildXLSXData(title: String, blocks: [DocBlock]) -> Data {
        var sheetRows: [(cells: [String], isHeader: Bool)] = []
        
        // A table in a mixed answer must not discard the surrounding derivation.
        if blocks.isEmpty { sheetRows.append(([title], true)) }
        for block in blocks {
            switch block {
            case .heading(_, let text):
                sheetRows.append(([text], true))
            case .paragraph(let text), .code(_, let text):
                for line in text.components(separatedBy: "\n") {
                    sheetRows.append(([line], false))
                }
            case .bullet(let text):
                sheetRows.append(([text], false))
            case .table(let headers, let rows):
                sheetRows.append((headers, true))
                for row in rows { sheetRows.append((row, false)) }
            case .divider:
                sheetRows.append(([], false))
            }
        }

        let maxCols = max(sheetRows.map { $0.cells.count }.max() ?? 1, 1)
        var colWidths = Array(repeating: 14.0, count: maxCols)
        for row in sheetRows {
            for (cIdx, val) in row.cells.enumerated() where cIdx < maxCols {
                let longestLine = val.components(separatedBy: "\n").map(\.count).max() ?? val.count
                colWidths[cIdx] = min(max(colWidths[cIdx], Double(longestLine) + 4.0), 48.0)
            }
        }
        
        let colsXML = colWidths.enumerated().map { idx, width in
            "<col min=\"\(idx + 1)\" max=\"\(idx + 1)\" width=\"\(String(format: "%.1f", width))\" customWidth=\"1\"/>"
        }.joined()
        
        var rowsXML = ""
        for (rIdx, row) in sheetRows.enumerated() {
            let rowNum = rIdx + 1
            let styleIdx = row.isHeader ? 1 : 2
            rowsXML += "<row r=\"\(rowNum)\">"
            for (cIdx, val) in row.cells.enumerated() {
                let cellRef = "\(excelColumnLetter(cIdx))\(rowNum)"
                let trimmedNum = val.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: ",", with: ".")
                if !row.isHeader,
                   !trimmedNum.isEmpty,
                   !trimmedNum.hasPrefix("0") || trimmedNum == "0" || trimmedNum.hasPrefix("0."),
                   trimmedNum.filter({ $0.isNumber }).count <= 15,
                   Double(trimmedNum)?.isFinite == true,
                   trimmedNum.range(of: #"^-?\d+(\.\d+)?$"#, options: .regularExpression) != nil {
                    rowsXML += "<c r=\"\(cellRef)\" s=\"\(styleIdx)\"><v>\(trimmedNum)</v></c>"
                } else {
                    rowsXML += "<c r=\"\(cellRef)\" t=\"inlineStr\" s=\"\(styleIdx)\"><is><t xml:space=\"preserve\">\(xmlEscape(val))</t></is></c>"
                }
            }
            rowsXML += "</row>"
        }
        
        let root = Self.openXMLRoot
        let contentTypesNS = "\(root)/package/2006/content-types"
        let relsNS = "\(root)/package/2006/relationships"
        let officeDocRel = "\(root)/officeDocument/2006/relationships/officeDocument"
        let worksheetRel = "\(root)/officeDocument/2006/relationships/worksheet"
        let stylesRel = "\(root)/officeDocument/2006/relationships/styles"
        let spreadNS = "\(root)/spreadsheetml/2006/main"
        let rNS = "\(root)/officeDocument/2006/relationships"
        
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="\(contentTypesNS)">
          <Default ContentType="application/vnd.openxmlformats-package.relationships+xml" Extension="rels"/>
          <Default ContentType="application/xml" Extension="xml"/>
          <Override ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml" PartName="/xl/workbook.xml"/>
          <Override ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml" PartName="/xl/worksheets/sheet1.xml"/>
          <Override ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml" PartName="/xl/styles.xml"/>
        </Types>
        """
        
        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="\(relsNS)">
          <Relationship Id="rId1" Target="xl/workbook.xml" Type="\(officeDocRel)"/>
        </Relationships>
        """
        
        let workbookRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="\(relsNS)">
          <Relationship Id="rId1" Target="worksheets/sheet1.xml" Type="\(worksheetRel)"/>
          <Relationship Id="rId2" Target="styles.xml" Type="\(stylesRel)"/>
        </Relationships>
        """
        
        let workbookXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="\(spreadNS)" xmlns:r="\(rNS)">
          <sheets>
            <sheet name="OmniMind" sheetId="1" r:id="rId1"/>
          </sheets>
        </workbook>
        """
        
        let stylesXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <styleSheet xmlns="\(spreadNS)">
          <fonts count="2">
            <font><sz val="11"/><name val="Calibri"/></font>
            <font><b/><sz val="11"/><name val="Calibri"/></font>
          </fonts>
          <fills count="3">
            <fill><patternFill patternType="none"/></fill>
            <fill><patternFill patternType="gray125"/></fill>
            <fill><patternFill patternType="solid"><fgColor rgb="FFDCEBFF"/><bgColor indexed="64"/></patternFill></fill>
          </fills>
          <borders count="2">
            <border><left/><right/><top/><bottom/><diagonal/></border>
            <border>
              <left style="thin"><color rgb="FFD0D0D0"/></left>
              <right style="thin"><color rgb="FFD0D0D0"/></right>
              <top style="thin"><color rgb="FFD0D0D0"/></top>
              <bottom style="thin"><color rgb="FFD0D0D0"/></bottom>
              <diagonal/>
            </border>
          </borders>
          <cellStyleXfs count="1">
            <xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>
          </cellStyleXfs>
          <cellXfs count="3">
            <xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>
            <xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">
              <alignment vertical="top" wrapText="1"/>
            </xf>
            <xf numFmtId="0" fontId="0" fillId="0" borderId="1" xfId="0" applyBorder="1" applyAlignment="1">
              <alignment vertical="top" wrapText="1"/>
            </xf>
          </cellXfs>
          <cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
        </styleSheet>
        """
        
        let sheetXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="\(spreadNS)">
          <cols>\(colsXML)</cols>
          <sheetData>\(rowsXML)</sheetData>
        </worksheet>
        """
        
        return MinimalZipWriter.buildArchive(entries: [
            ("[Content_Types].xml", Data(contentTypes.utf8)),
            ("_rels/.rels", Data(rootRels.utf8)),
            ("xl/_rels/workbook.xml.rels", Data(workbookRels.utf8)),
            ("xl/workbook.xml", Data(workbookXML.utf8)),
            ("xl/styles.xml", Data(stylesXML.utf8)),
            ("xl/worksheets/sheet1.xml", Data(sheetXML.utf8))
        ])
    }
    
    private func excelColumnLetter(_ zeroBasedIndex: Int) -> String {
        var n = zeroBasedIndex + 1
        var result = ""
        while n > 0 {
            let rem = (n - 1) % 26
            result = String(UnicodeScalar(65 + rem)!) + result
            n = (n - 1) / 26
        }
        return result
    }
    
    private func buildPPTXData(title: String, blocks: [DocBlock]) -> Data {
        var slides: [(String, [String])] = []
        var heading = title
        var lines: [String] = []
        var headingPending = false
        func flush() {
            if !lines.isEmpty { headingPending = false; slides.append((heading, lines)); lines = [] }
        }
        func add(_ text: String) {
            for line in text.components(separatedBy: .newlines) where !line.isEmpty {
                var rest = line[...]
                while !rest.isEmpty {
                    let end = rest.index(rest.startIndex, offsetBy: min(rest.count, 86))
                    let chunk = String(rest[..<end])
                    lines.append(chunk)
                    rest = rest[end...]
                    if lines.count >= 8 { flush() }
                }
            }
        }
        for block in blocks {
            switch block {
            case .heading(_, let text):
                if headingPending && lines.isEmpty { slides.append((heading, [])) }
                flush()
                heading = text
                headingPending = true
            case .paragraph(let text): add(text)
            case .bullet(let text): add("• " + text)
            case .code(_, let text): add(text)
            case .table(let headers, let rows):
                add(headers.joined(separator: " | "))
                for row in rows { add(row.joined(separator: " | ")) }
            case .divider: flush()
            }
        }
        flush()
        if headingPending { slides.append((heading, [])) }
        if slides.isEmpty { slides = [(heading, [title])] }
        var entries: [(path: String, data: Data)] = PptxTemplate.parts.compactMap { name, encoded in
            Data(base64Encoded: encoded).map { (path: name, data: $0) }
        }
        func put(_ path: String, _ xml: String) { entries.append((path: path, data: Data(xml.utf8))) }
        let content = PptxTemplate.text("[Content_Types].xml")
        let pres = PptxTemplate.text("ppt/presentation.xml")
        let rel = PptxTemplate.text("ppt/_rels/presentation.xml.rels")
        var overrides = "", ids = "", relations = ""
        for (index, slide) in slides.enumerated() {
            let n = index + 1
            let rid = n + 6
            overrides += "<Override PartName=\"/ppt/slides/slide\(n).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slide+xml\"/>"
            ids += "<p:sldId id=\"\(255+n)\" r:id=\"rId\(rid)\"/>"
            relations += "<Relationship Id=\"rId\(rid)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide\" Target=\"slides/slide\(n).xml\"/>"
            let body = slide.1.map(xmlEscape).joined(separator: "</a:t></a:r><a:br/><a:r><a:rPr sz=\"1800\"/><a:t>")
            // Replace the body before title so user content cannot be treated as a template marker.
            let template = PptxTemplate.text("ppt/slides/slide1.xml")
            let pieces = template.components(separatedBy: "OMNI_TITLE")
            let tail = pieces[1].replacingOccurrences(of: "OMNI_BODY", with: body)
            put("ppt/slides/slide\(n).xml", pieces[0] + xmlEscape(String(slide.0.prefix(85))) + tail)
            put("ppt/slides/_rels/slide\(n).xml.rels", PptxTemplate.text("ppt/slides/_rels/slide1.xml.rels"))
        }
        put("[Content_Types].xml", content.replacingOccurrences(of: #"<Override PartName="/ppt/slides/slide1.xml"[^>]*/>"#, with: overrides, options: .regularExpression))
        put("ppt/presentation.xml", pres.replacingOccurrences(of: #"<p:sldId id="256" r:id="rId7"/>"#, with: ids))
        put("ppt/_rels/presentation.xml.rels", rel.replacingOccurrences(of: #"<Relationship Id="rId7"[^>]*/>"#, with: relations, options: .regularExpression))
        return MinimalZipWriter.buildArchive(entries: entries)
    }

    private func xmlEscape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            let v = scalar.value
            let isValidXML10 = (v == 0x09) || (v == 0x0A) || (v == 0x0D)
                || (v >= 0x20 && v <= 0xD7FF)
                || (v >= 0xE000 && v <= 0xFFFD)
                || (v >= 0x10000 && v <= 0x10FFFF)
            if !isValidXML10 { continue }
            
            switch scalar {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}

// MARK: - Чистый Swift ZIP-архиватор (STORE + IEEE CRC32)
private enum MinimalZipWriter {
    private static let crcTable: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()
    
    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
    
    private static func appendLE(_ value: UInt16, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
    
    private static func appendLE(_ value: UInt32, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
    
    static func buildArchive(entries: [(path: String, data: Data)]) -> Data {
        var archive = Data()
        var centralDirectory = Data()
        
        for entry in entries {
            let nameData = Data(entry.path.utf8)
            let fileData = entry.data
            let crc = crc32(fileData)
            let size = UInt32(fileData.count)
            let localHeaderOffset = UInt32(archive.count)
            
            appendLE(UInt32(0x04034b50), to: &archive)
            appendLE(UInt16(20), to: &archive)
            appendLE(UInt16(0x0800), to: &archive)
            appendLE(UInt16(0), to: &archive)
            appendLE(UInt16(0), to: &archive)
            appendLE(UInt16(0x0021), to: &archive)
            appendLE(crc, to: &archive)
            appendLE(size, to: &archive)
            appendLE(size, to: &archive)
            appendLE(UInt16(nameData.count), to: &archive)
            appendLE(UInt16(0), to: &archive)
            archive.append(nameData)
            archive.append(fileData)
            
            appendLE(UInt32(0x02014b50), to: &centralDirectory)
            appendLE(UInt16(20), to: &centralDirectory)
            appendLE(UInt16(20), to: &centralDirectory)
            appendLE(UInt16(0x0800), to: &centralDirectory)
            appendLE(UInt16(0), to: &centralDirectory)
            appendLE(UInt16(0), to: &centralDirectory)
            appendLE(UInt16(0x0021), to: &centralDirectory)
            appendLE(crc, to: &centralDirectory)
            appendLE(size, to: &centralDirectory)
            appendLE(size, to: &centralDirectory)
            appendLE(UInt16(nameData.count), to: &centralDirectory)
            appendLE(UInt16(0), to: &centralDirectory)
            appendLE(UInt16(0), to: &centralDirectory)
            appendLE(UInt16(0), to: &centralDirectory)
            appendLE(UInt16(0), to: &centralDirectory)
            appendLE(UInt32(0), to: &centralDirectory)
            appendLE(localHeaderOffset, to: &centralDirectory)
            centralDirectory.append(nameData)
        }
        
        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
        archive.append(centralDirectory)
        
        appendLE(UInt32(0x06054b50), to: &archive)
        appendLE(UInt16(0), to: &archive)
        appendLE(UInt16(0), to: &archive)
        appendLE(UInt16(entries.count), to: &archive)
        appendLE(UInt16(entries.count), to: &archive)
        appendLE(cdSize, to: &archive)
        appendLE(cdOffset, to: &archive)
        appendLE(UInt16(0), to: &archive)
        
        return archive
    }
}
