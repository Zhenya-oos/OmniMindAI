import Foundation
import SwiftUI

enum HardwareFitLevel: Hashable {
    case comfortable
    case tight
    case impossibleDisk
    case impossibleRAM
    case component
    case unsupported
    
    var badgeTitle: String {
        switch self {
        case .comfortable: return "Хватает ОЗУ"
        case .tight: return "Впритык"
        case .impossibleDisk: return "Нет места"
        case .impossibleRAM: return "Не влезет в ОЗУ"
        case .component: return "Компонент"
        case .unsupported: return "Несовместимо"
        }
    }
    
    var iconName: String {
        switch self {
        case .comfortable: return "checkmark.seal.fill"
        case .tight: return "exclamationmark.triangle.fill"
        case .impossibleDisk: return "externaldrive.badge.xmark"
        case .impossibleRAM: return "flame.fill"
        case .component: return "puzzlepiece.extension"
        case .unsupported: return "exclamationmark.octagon.fill"
        }
    }
    
    var color: Color {
        switch self {
        case .comfortable: return .green
        case .tight: return .orange
        case .impossibleDisk, .impossibleRAM, .component, .unsupported: return .red
        }
    }
    
    var isRisky: Bool {
        self != .comfortable
    }
}

struct HardwareFitAssessment: Hashable {
    let level: HardwareFitLevel
    let requiredRAMGB: Double
    let modelSizeGB: Double
    let warningMessage: String?
}

struct DeviceHardwareInfo {
    let totalRAMBytes: UInt64
    let freeDiskBytes: Int64
    
    var totalRAMGB: Double {
        Double(totalRAMBytes) / 1_073_741_824.0
    }
    
    var safeAppRAMBudgetGB: Double {
        if totalRAMGB >= 7.5 {
            return totalRAMGB * 0.62
        } else if totalRAMGB >= 5.5 {
            return totalRAMGB * 0.56
        } else {
            return totalRAMGB * 0.48
        }
    }
    
    var freeDiskGB: Double {
        Double(max(freeDiskBytes, 0)) / 1_073_741_824.0
    }
    
    var formattedRAM: String {
        String(format: "%.0f ГБ ОЗУ", totalRAMGB.rounded())
    }
    
    var formattedRAMBudget: String {
        String(format: "~%.1f ГБ под ИИ", safeAppRAMBudgetGB)
    }
    
    var formattedFreeDisk: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: max(freeDiskBytes, 0))
    }
    
    static func current() -> DeviceHardwareInfo {
        DeviceHardwareInfo(
            totalRAMBytes: ProcessInfo.processInfo.physicalMemory,
            freeDiskBytes: availableDiskSpaceBytes()
        )
    }
    
    static func availableDiskSpaceBytes() -> Int64 {
        let homeURL = URL(fileURLWithPath: NSHomeDirectory())
        if let values = try? homeURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let important = values.volumeAvailableCapacityForImportantUsage {
            return important
        }
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
           let free = attrs[.systemFreeSize] as? NSNumber {
            return free.int64Value
        }
        return 0
    }
    
    func assess(modelSizeBytes: Int64, fileName: String? = nil, checkDisk: Bool = true) -> HardwareFitAssessment {
        let sizeGB = Double(max(modelSizeBytes, 0)) / 1_073_741_824.0
        let requiredRAM = sizeGB * 1.25 + 0.35
        let requiredDisk = Int64(Double(max(0, modelSizeBytes)) * 1.15) + 300_000_000
        if let fileName, let reason = GGUFFilePolicy.unsupportedReason(fileName) {
            return HardwareFitAssessment(level: .unsupported, requiredRAMGB: requiredRAM, modelSizeGB: sizeGB, warningMessage: reason)
        }
        if let fileName, let kind = GGUFFilePolicy.component(fileName, size: modelSizeBytes) {
            return HardwareFitAssessment(level: .component, requiredRAMGB: requiredRAM, modelSizeGB: sizeGB, warningMessage: kind + ". Этот файл нельзя запустить отдельно.")
        }
        
        if checkDisk && modelSizeBytes > 0 && freeDiskBytes < requiredDisk {
            let needStr = String(format: "%.1f ГБ", Double(requiredDisk) / 1_073_741_824.0)
            let diskMessage: String
            if sizeGB >= 20.0 {
                diskMessage = "Недостаточно места на накопителе iPhone: этому файлу требуется минимум \(needStr), а свободно \(formattedFreeDisk). Такие тяжёлые веса рассчитаны на ПК/сервер — выбери модель с меньшим числом параметров (1B–4B)."
            } else {
                diskMessage = "Недостаточно свободного места на диске: модели нужно минимум \(needStr) (с запасом под сохранение), а свободно \(formattedFreeDisk). Освободи место или выбери файл поменьше."
            }
            return HardwareFitAssessment(
                level: .impossibleDisk,
                requiredRAMGB: requiredRAM,
                modelSizeGB: sizeGB,
                warningMessage: diskMessage
            )
        }
        
        if requiredRAM > safeAppRAMBudgetGB * 1.05 {
            let reqStr = String(format: "%.1f ГБ", requiredRAM)
            let budgetStr = String(format: "%.1f ГБ", safeAppRAMBudgetGB)
            let advice = smartRAMAdvice(fileName: fileName, sizeGB: sizeGB)
            return HardwareFitAssessment(
                level: .impossibleRAM,
                requiredRAMGB: requiredRAM,
                modelSizeGB: sizeGB,
                warningMessage: "Слишком велика для ОЗУ iPhone: модели нужно ~\(reqStr), а системе безопасно доступно ~\(budgetStr). При запуске iOS (Jetsam) закроет приложение — \(advice)"
            )
        }
        
        if requiredRAM > safeAppRAMBudgetGB * 0.80 {
            let reqStr = String(format: "%.1f ГБ", requiredRAM)
            return HardwareFitAssessment(
                level: .tight,
                requiredRAMGB: requiredRAM,
                modelSizeGB: sizeGB,
                warningMessage: "Встанет впритык (~\(reqStr) ОЗУ). iPhone может греться — перед запуском лучше закрыть тяжёлые приложения."
            )
        }
        
        return HardwareFitAssessment(
            level: .comfortable,
            requiredRAMGB: requiredRAM,
            modelSizeGB: sizeGB,
            warningMessage: nil
        )
    }
    
    private func smartRAMAdvice(fileName: String?, sizeGB: Double) -> String {
        let upper = (fileName ?? "").uppercased()
        let isQ2OrQ3 = upper.contains("Q2") || upper.contains("Q3") || upper.contains("IQ2") || upper.contains("IQ3")
        let isQ4 = upper.contains("Q4") || upper.contains("IQ4")
        
        if sizeGB >= 10.0 || isQ2OrQ3 {
            return "выбери модель с меньшим числом параметров (1B–4B)."
        }
        if isQ4 {
            return "попробуй квантизацию Q2/Q3 или модель с меньшим числом параметров (1B–4B)."
        }
        return "выбери более компактную квантизацию (Q4/Q3) или модель с меньшим числом параметров."
    }
}

// MARK: - Модели каталога Hugging Face
struct HFModelRepo: Identifiable, Hashable {
    let id: String
    let downloads: Int
    let likes: Int
    let tags: [String]
    
    var author: String {
        id.split(separator: "/").first.map(String.init) ?? "HuggingFace"
    }
    
    var repoName: String {
        let parts = id.split(separator: "/", maxSplits: 1)
        return parts.count == 2 ? String(parts[1]) : id
    }
    
    var formattedDownloads: String {
        if downloads >= 1_000_000 {
            return String(format: "%.1fM", Double(downloads) / 1_000_000.0)
        } else if downloads >= 1_000 {
            return String(format: "%.1fK", Double(downloads) / 1_000.0)
        }
        return "\(downloads)"
    }
}

struct HFGGUFFile: Identifiable, Hashable {
    var id: String { "\(repoId)/\(path)" }
    let repoId: String
    let path: String
    let fileName: String
    let sizeBytes: Int64
    let downloadURL: String
    
    var quantizationBadge: String {
        GGUFFilePolicy.quant(fileName) ?? "GGUF"
    }
    
    var formattedSize: String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useGB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: max(sizeBytes, 0))
    }
}

// MARK: - Клиент API Hugging Face
final class HuggingFaceCatalogService {
    static let shared = HuggingFaceCatalogService()
    private init() {}
    
    private struct RawHFModel: Decodable {
        let id: String
        let downloads: Int?
        let likes: Int?
        let tags: [String]?
    }
    
    private struct RawTreeEntry: Decodable {
        struct LFSInfo: Decodable {
            let size: Int64?
        }
        let type: String?
        let path: String
        let size: Int64?
        let lfs: LFSInfo?
    }
    
    func searchGGUFRepos(query: String, limit: Int = 25) async throws -> [HFModelRepo] {
        var components = URLComponents(string: "https://huggingface.co/api/models")!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "filter", value: "gguf"),
            URLQueryItem(name: "sort", value: "downloads"),
            URLQueryItem(name: "direction", value: "-1"),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            items.insert(URLQueryItem(name: "search", value: trimmed), at: 0)
        }
        components.queryItems = items
        
        guard let url = components.url else { throw URLError(.badURL) }
        
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("OmniMindAI/1.5 (iOS)", forHTTPHeaderField: "User-Agent")
        
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "HTTP", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "Hugging Face вернул код \(http.statusCode)."
            ])
        }
        
        let decoded = try JSONDecoder().decode([RawHFModel].self, from: data)
        var seen = Set<String>()
        let repos = decoded.filter { seen.insert($0.id).inserted }.map { raw in
            HFModelRepo(
                id: raw.id,
                downloads: raw.downloads ?? 0,
                likes: raw.likes ?? 0,
                tags: raw.tags ?? []
            )
        }
        guard !trimmed.isEmpty else { return repos }
        let normalized = trimmed.lowercased().filter { $0.isLetter || $0.isNumber }
        return repos.enumerated().sorted { a, b in
            let aMatch = a.element.id.lowercased().filter { $0.isLetter || $0.isNumber }.contains(normalized)
            let bMatch = b.element.id.lowercased().filter { $0.isLetter || $0.isNumber }.contains(normalized)
            return aMatch == bMatch ? a.offset < b.offset : aMatch
        }.map(\.element)
    }
    
    func fetchGGUFFiles(repoId: String) async throws -> [HFGGUFFile] {
        guard let url = URL(string: "https://huggingface.co/api/models/\(repoId)/tree/main?recursive=true") else {
            throw URLError(.badURL)
        }
        
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("OmniMindAI/1.5 (iOS)", forHTTPHeaderField: "User-Agent")
        
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw NSError(domain: "HTTP", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "Не удалось получить файлы модели (код \(http.statusCode))."
            ])
        }
        
        let entries = try JSONDecoder().decode([RawTreeEntry].self, from: data)
        let shardRegex = try? NSRegularExpression(pattern: #"-\d{5}-of-\d{5}\.gguf$"#, options: .caseInsensitive)
        
        let files: [HFGGUFFile] = entries.compactMap { entry in
            guard entry.type == "file" else { return nil }
            let lowerPath = entry.path.lowercased()
            guard lowerPath.hasSuffix(".gguf") else { return nil }
            // Show projectors explicitly as non-runnable components.
            if let shardRegex,
               shardRegex.firstMatch(in: lowerPath, range: NSRange(lowerPath.startIndex..., in: lowerPath)) != nil {
                return nil
            }
            
            let fileName = (entry.path as NSString).lastPathComponent
            let size = entry.lfs?.size ?? entry.size ?? 0
            let encodedPath = entry.path
                .split(separator: "/")
                .map { segment in
                    String(segment).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(segment)
                }
                .joined(separator: "/")
            
            let downloadURL = "https://huggingface.co/\(repoId)/resolve/main/\(encodedPath)?download=true"
            return HFGGUFFile(
                repoId: repoId,
                path: entry.path,
                fileName: fileName,
                sizeBytes: size,
                downloadURL: downloadURL
            )
        }
        
        return files.sorted { $0.sizeBytes < $1.sizeBytes }
    }
}
