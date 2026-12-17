import SwiftUI
import UniformTypeIdentifiers

struct LocalModelsView: View {
    @ObservedObject private var llmService = LocalLLMService.shared
    
    @State private var hardware = DeviceHardwareInfo.current()
    @State private var downloadedFiles: [String] = []
    @State private var isImportingFile = false
    @State private var importProgressText: String = "Копирование..."
    @State private var isLoadingModel = false
    @State private var loadingFileName: String?
    @State private var statusAlertMessage: String?
    @State private var modelToDelete: String?
    @State private var isShowingHFCatalog = false
    
    @State private var pendingRiskyAction: (title: String, message: String, action: () -> Void)?
    
    var body: some View {
        NavigationStack {
            List {
                // MARK: - 1. Статус движка и детектор железа iPhone
                Section {
                    if llmService.isModelLoaded, let activeName = llmService.loadedModelName {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .foregroundColor(.green)
                            VStack(alignment: .leading, spacing: 2) {
                                let archSuffix = llmService.loadedModelArchitecture.map { " • \($0)" } ?? ""
                                Text("Активна в памяти (Metal GPU\(archSuffix))")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Text(humanReadableGGUFName(activeName))
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                            }
                        }
                    } else {
                        HStack(spacing: 12) {
                            Image(systemName: "cpu")
                                .font(.title2)
                                .foregroundColor(.secondary)
                            Text("Локальная модель не загружена в ОЗУ")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    HStack(spacing: 10) {
                        HardwareMetricPill(
                            icon: "memorychip",
                            title: hardware.formattedRAM,
                            subtitle: hardware.formattedRAMBudget,
                            color: .purple
                        )
                        HardwareMetricPill(
                            icon: "internaldrive",
                            title: hardware.formattedFreeDisk,
                            subtitle: "свободно на диске",
                            color: hardware.freeDiskGB < 3.0 ? .red : .blue
                        )
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text("Состояние движка и железо iPhone")
                }
                
                // MARK: - 2. Прогресс текущей загрузки (Подключение / Скачивание / Проверка)
                if llmService.downloadPhase != .idle || llmService.downloadError != nil {
                    Section {
                        if llmService.downloadPhase != .idle {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    if llmService.downloadPhase == .connecting || llmService.downloadPhase == .verifying {
                                        ProgressView()
                                            .scaleEffect(0.8)
                                    }
                                    Text(downloadHeaderTitle)
                                        .font(.caption)
                                        .fontWeight(.medium)
                                        .lineLimit(1)
                                    Spacer()
                                    if llmService.downloadPhase == .downloading {
                                        Text("\(Int(llmService.downloadProgress * 100))%")
                                            .font(.caption)
                                            .monospacedDigit()
                                    }
                                }
                                
                                if llmService.downloadPhase == .downloading {
                                    ProgressView(value: llmService.downloadProgress)
                                }
                                
                                HStack {
                                    if llmService.downloadPhase == .connecting {
                                        Text(llmService.downloadingFileName ?? "Ожидание ответа Hugging Face...")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    } else if llmService.downloadPhase == .verifying {
                                        Text("Проверка заголовка GGUF и сохранение...")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    } else if llmService.totalMB > 0 {
                                        Text(String(format: "%.0f / %.0f МБ", llmService.downloadedMB, llmService.totalMB))
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    } else {
                                        Text(String(format: "Скачано: %.0f МБ", llmService.downloadedMB))
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    if llmService.downloadPhase != .verifying {
                                        Button("Отменить", role: .destructive) {
                                            llmService.cancelDownload()
                                        }
                                        .font(.caption)
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        
                        if let error = llmService.downloadError {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(error)
                                    .font(.caption)
                                    .foregroundColor(.red)
                                Button("Скрыть ошибку") {
                                    llmService.downloadError = nil
                                }
                                .font(.caption2)
                            }
                        }
                    } header: {
                        Text("Загрузка файла")
                    }
                }
                
                // MARK: - 3. Модели на устройстве + Нативный импорт .gguf
                Section {
                    if downloadedFiles.isEmpty {
                        Text("На устройстве пока нет скачанных .gguf файлов.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(downloadedFiles, id: \.self) { fileName in
                            let sizeBytes = llmService.fileSizeBytes(for: fileName) ?? 0
                            let assessment = hardware.assess(modelSizeBytes: sizeBytes, fileName: fileName, checkDisk: false)
                            
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(humanReadableGGUFName(fileName))
                                            .font(.subheadline)
                                            .fontWeight(.semibold)
                                            .lineLimit(1)
                                        
                                        HStack(spacing: 6) {
                                            Text(llmService.fileSizeLabel(for: fileName))
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                            HardwareFitBadge(level: assessment.level)
                                        }
                                    }
                                    
                                    Spacer()
                                    
                                    if llmService.loadedModelName == fileName {
                                        Text("Активна")
                                            .font(.caption)
                                            .fontWeight(.semibold)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(Color.green.opacity(0.18))
                                            .foregroundColor(.green)
                                            .cornerRadius(8)
                                    } else if isLoadingModel && loadingFileName == fileName {
                                        ProgressView()
                                    } else {
                                        Button("Загрузить") {
                                            if assessment.level == .impossibleRAM, let warn = assessment.warningMessage {
                                                pendingRiskyAction = (
                                                    title: "Осторожно: тяжёлая модель",
                                                    message: warn,
                                                    action: { activateModel(fileName: fileName) }
                                                )
                                            } else {
                                                activateModel(fileName: fileName)
                                            }
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                        .disabled(isLoadingModel)
                                    }
                                    
                                    Button(role: .destructive) {
                                        modelToDelete = fileName
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundColor(.red)
                                            .padding(6)
                                    }
                                    .buttonStyle(.borderless)
                                    .disabled(isLoadingModel)
                                }
                                
                                if assessment.level == .impossibleRAM, let warn = assessment.warningMessage {
                                    Text(warn)
                                        .font(.caption2)
                                        .foregroundColor(.red)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    
                    Button {
                        openNativeGGUFPicker()
                    } label: {
                        HStack {
                            Label(
                                isImportingFile ? importProgressText : "Импортировать .gguf из «Файлов»",
                                systemImage: "folder.badge.plus"
                            )
                            if isImportingFile {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isImportingFile)
                } header: {
                    Text("Установленные модели (\(downloadedFiles.count))")
                } footer: {
                    Text("Нативный выбор без лишнего копирования в ОЗУ (asCopy: false) — безопасно для файлов на несколько гигабайт.")
                }
                
                // MARK: - 4. Рекомендуемые модели (Gemma 3 + Llama 3.2) и Каталог Hugging Face
                Section {
                    ForEach(LocalModelPreset.presets) { preset in
                        let assessment = hardware.assess(
                            modelSizeBytes: preset.estimatedSizeBytes,
                            fileName: preset.fileName,
                            checkDisk: true
                        )
                        
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .top) {
                                Text(preset.name)
                                    .font(.headline)
                                Spacer()
                                Text(preset.sizeLabel)
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.blue.opacity(0.15))
                                    .foregroundColor(.blue)
                                    .cornerRadius(6)
                            }
                            
                            Text(preset.description)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            HStack(spacing: 8) {
                                HardwareFitBadge(level: assessment.level)
                                Text(String(format: "Нужно ~%.1f ГБ ОЗУ", assessment.requiredRAMGB))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            
                            if let warning = assessment.warningMessage {
                                Text(warning)
                                    .font(.caption2)
                                    .foregroundColor(assessment.level.color)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            
                            if llmService.isModelDownloaded(preset.fileName) {
                                Label("Уже скачана", systemImage: "checkmark.circle")
                                    .font(.caption)
                                    .foregroundColor(.green)
                                    .padding(.top, 2)
                            } else {
                                Button {
                                    requestDownload(
                                        fileName: preset.fileName,
                                        url: preset.downloadURL,
                                        sizeBytes: preset.estimatedSizeBytes,
                                        assessment: assessment
                                    )
                                } label: {
                                    Label("Скачать модель", systemImage: "arrow.down.circle.fill")
                                        .font(.subheadline)
                                }
                                .disabled(llmService.downloadPhase != .idle)
                                .padding(.top, 2)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    
                    Button {
                        isShowingHFCatalog = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass.circle.fill")
                                .font(.title2)
                                .foregroundColor(.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Поиск в каталоге Hugging Face")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.primary)
                                Text("Gemma 3/4, Llama, DeepSeek и тысячи GGUF с проверкой под iPhone")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Рекомендуемые модели и каталог")
                }
            }
            .navigationTitle("Локальные модели")
            .onAppear {
                refreshFilesList()
                hardware = DeviceHardwareInfo.current()
            }
            .onChange(of: llmService.downloadPhase) { _, phase in
                if phase == .idle {
                    refreshFilesList()
                    hardware = DeviceHardwareInfo.current()
                }
            }
            .sheet(isPresented: $isShowingHFCatalog, onDismiss: {
                refreshFilesList()
                hardware = DeviceHardwareInfo.current()
            }) {
                HuggingFaceCatalogSheet(hardware: hardware)
            }
            .onDrop(of: [.fileURL, .item, .data], isTargeted: nil) { providers in
                guard !isImportingFile, let provider = providers.first else { return false }
                _ = provider.loadObject(ofClass: URL.self) { url, error in
                    DispatchQueue.main.async {
                        if let url {
                            handleIncomingFile(url: url)
                        } else if let error {
                            statusAlertMessage = "Ошибка перетаскивания: \(error.localizedDescription)"
                        }
                    }
                }
                return true
            }
            .confirmationDialog(
                "Удалить модель с устройства?",
                isPresented: Binding(
                    get: { modelToDelete != nil },
                    set: { if !$0 { modelToDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Удалить файл", role: .destructive) {
                    if let file = modelToDelete {
                        llmService.deleteModel(fileName: file)
                        refreshFilesList()
                        hardware = DeviceHardwareInfo.current()
                    }
                    modelToDelete = nil
                }
                Button("Отмена", role: .cancel) {
                    modelToDelete = nil
                }
            } message: {
                Text("Файл \(modelToDelete ?? "") будет удалён из памяти iPhone.")
            }
            .alert(
                pendingRiskyAction?.title ?? "Внимание",
                isPresented: Binding(
                    get: { pendingRiskyAction != nil },
                    set: { if !$0 { pendingRiskyAction = nil } }
                )
            ) {
                Button("Всё равно продолжить", role: .destructive) {
                    let act = pendingRiskyAction?.action
                    pendingRiskyAction = nil
                    act?()
                }
                Button("Отмена", role: .cancel) {
                    pendingRiskyAction = nil
                }
            } message: {
                Text(pendingRiskyAction?.message ?? "")
            }
            .alert("OmniMind AI", isPresented: Binding(
                get: { statusAlertMessage != nil },
                set: { if !$0 { statusAlertMessage = nil } }
            )) {
                Button("ОК", role: .cancel) { statusAlertMessage = nil }
            } message: {
                Text(statusAlertMessage ?? "")
            }
        }
    }
    
    private var downloadHeaderTitle: String {
        switch llmService.downloadPhase {
        case .connecting:
            return "Подключение к серверу..."
        case .downloading:
            return "Скачивание: \(llmService.downloadingFileName ?? "модель")"
        case .verifying:
            return "Проверка файла..."
        case .idle:
            return ""
        }
    }
    
    private func openNativeGGUFPicker() {
        guard !isImportingFile else { return }
        NativeDocumentPicker.present(
            contentTypes: [.data, .item],
            asCopy: false,
            allowsMultipleSelection: false
        ) { urls in
            guard let url = urls.first else { return }
            handleIncomingFile(url: url)
        }
    }
    
    private func requestDownload(fileName: String, url: String, sizeBytes: Int64, assessment: HardwareFitAssessment) {
        if assessment.level == .impossibleDisk {
            statusAlertMessage = assessment.warningMessage
            return
        }
        if assessment.level == .impossibleRAM, let warn = assessment.warningMessage {
            pendingRiskyAction = (
                title: "Тяжёлая модель для этого iPhone",
                message: warn,
                action: {
                    llmService.downloadModel(fileName: fileName, downloadURL: url, expectedSizeBytes: sizeBytes)
                }
            )
            return
        }
        llmService.downloadModel(fileName: fileName, downloadURL: url, expectedSizeBytes: sizeBytes)
    }
    
    // MARK: - Потоковое фоновое копирование .gguf (без Jetsam и без Swift 6 warnings)
    private func handleIncomingFile(url: URL) {
        guard !isImportingFile else { return }
        
        let rawName = url.lastPathComponent
        guard rawName.lowercased().contains(".gguf") else {
            statusAlertMessage = "Выбран неподходящий файл («\(rawName)»). Нужен файл формата .gguf"
            return
        }
        
        let cleanFileName: String
        if let range = rawName.range(of: ".gguf", options: .caseInsensitive) {
            cleanFileName = String(rawName[..<range.upperBound])
        } else {
            cleanFileName = rawName
        }
        
        isImportingFile = true
        importProgressText = "Подготовка файла..."
        
        Task.detached(priority: .userInitiated) {
            let destinationDir = await LocalLLMService.shared.modelsDirectory
            let result = Result<Void, Error> {
                try Self.performStreamedGGUFImport(
                    sourceURL: url,
                    destinationDir: destinationDir,
                    cleanFileName: cleanFileName,
                    onProgress: { status in
                        Task { @MainActor in
                            importProgressText = status
                        }
                    }
                )
            }
            
            await MainActor.run {
                isImportingFile = false
                importProgressText = "Копирование..."
                switch result {
                case .success:
                    refreshFilesList()
                    hardware = DeviceHardwareInfo.current()
                    statusAlertMessage = "Модель «\(humanReadableGGUFName(cleanFileName))» успешно добавлена!"
                case .failure(let error):
                    statusAlertMessage = "Не удалось импортировать модель: \(error.localizedDescription)"
                }
            }
        }
    }
    
    private nonisolated static func performStreamedGGUFImport(
        sourceURL: URL,
        destinationDir: URL,
        cleanFileName: String,
        onProgress: @escaping @Sendable (String) -> Void
    ) throws {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { sourceURL.stopAccessingSecurityScopedResource() }
        }
        
        try FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        let destination = destinationDir.appendingPathComponent(cleanFileName)
        let tempDestination = destinationDir.appendingPathComponent(".\(UUID().uuidString).importing")
        
        var coordinationError: NSError?
        var copyError: Error?
        
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: sourceURL, options: [.withoutChanges], error: &coordinationError) { coordinatedURL in
            do {
                if FileManager.default.fileExists(atPath: tempDestination.path) {
                    try FileManager.default.removeItem(at: tempDestination)
                }
                
                let resourceValues = try? coordinatedURL.resourceValues(forKeys: [.fileSizeKey])
                let totalBytes = Int64(resourceValues?.fileSize ?? 0)
                
                if totalBytes > 0 {
                    let freeBytes = DeviceHardwareInfo.availableDiskSpaceBytes()
                    if freeBytes < totalBytes + 200_000_000 {
                        let needGB = String(format: "%.1f ГБ", Double(totalBytes) / 1_073_741_824.0)
                        let freeGB = String(format: "%.1f ГБ", Double(max(freeBytes, 0)) / 1_073_741_824.0)
                        throw NSError(
                            domain: "OmniMindImport",
                            code: 8,
                            userInfo: [NSLocalizedDescriptionKey: "Недостаточно свободного места на диске: файл весит \(needGB), а свободно \(freeGB)."]
                        )
                    }
                }
                
                guard let inputStream = InputStream(url: coordinatedURL) else {
                    throw NSError(
                        domain: "OmniMindImport",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "iOS не разрешила чтение файла. Убедись, что файл скачан на iPhone (а не лежит в облаке iCloud)."]
                    )
                }
                
                guard FileManager.default.createFile(atPath: tempDestination.path, contents: nil),
                      let outputStream = OutputStream(url: tempDestination, append: false) else {
                    throw NSError(
                        domain: "OmniMindImport",
                        code: 2,
                        userInfo: [NSLocalizedDescriptionKey: "Не удалось создать файл в памяти приложения. Проверь свободное место."]
                    )
                }
                
                inputStream.open()
                outputStream.open()
                defer {
                    inputStream.close()
                    outputStream.close()
                }
                
                let bufferSize = 4 * 1024 * 1024
                let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
                defer { buffer.deallocate() }
                
                var copiedBytes: Int64 = 0
                var lastReportedPercent = -1
                var headerBytes: [UInt8] = []
                
                while true {
                    let bytesRead = inputStream.read(buffer, maxLength: bufferSize)
                    if bytesRead < 0 {
                        throw inputStream.streamError ?? NSError(
                            domain: "OmniMindImport",
                            code: 3,
                            userInfo: [NSLocalizedDescriptionKey: "Сбой чтения исходного файла."]
                        )
                    }
                    if bytesRead == 0 { break }
                    
                    if headerBytes.count < 4 {
                        let needed = min(4 - headerBytes.count, bytesRead)
                        for i in 0..<needed {
                            headerBytes.append(buffer[i])
                        }
                    }
                    
                    var totalWritten = 0
                    while totalWritten < bytesRead {
                        let written = outputStream.write(buffer.advanced(by: totalWritten), maxLength: bytesRead - totalWritten)
                        if written <= 0 {
                            throw outputStream.streamError ?? NSError(
                                domain: "OmniMindImport",
                                code: 4,
                                userInfo: [NSLocalizedDescriptionKey: "Не удалось записать данные (возможно, закончилось место на iPhone)."]
                            )
                        }
                        totalWritten += written
                    }
                    
                    copiedBytes += Int64(bytesRead)
                    if totalBytes > 0 {
                        let percent = Int((Double(copiedBytes) / Double(totalBytes)) * 100)
                        if percent != lastReportedPercent {
                            lastReportedPercent = percent
                            onProgress("Копирование: \(percent)%")
                        }
                    } else {
                        let copiedMB = copiedBytes / (1024 * 1024)
                        onProgress("Скопировано: \(copiedMB) МБ...")
                    }
                }
                
                guard copiedBytes > 1024 else {
                    try? FileManager.default.removeItem(at: tempDestination)
                    throw NSError(
                        domain: "OmniMindImport",
                        code: 5,
                        userInfo: [NSLocalizedDescriptionKey: "Файл оказался пустым (0 Б). Возможно, он ещё не докачался."]
                    )
                }
                
                if totalBytes > 0 && copiedBytes != totalBytes {
                    try? FileManager.default.removeItem(at: tempDestination)
                    throw NSError(
                        domain: "OmniMindImport",
                        code: 6,
                        userInfo: [NSLocalizedDescriptionKey: "Файл скопировался не полностью (\(copiedBytes) из \(totalBytes) Б)."]
                    )
                }
                
                let ggufMagic: [UInt8] = [0x47, 0x47, 0x55, 0x46]
                guard headerBytes == ggufMagic else {
                    try? FileManager.default.removeItem(at: tempDestination)
                    throw NSError(
                        domain: "OmniMindImport",
                        code: 7,
                        userInfo: [NSLocalizedDescriptionKey: "Файл повреждён или не является моделью GGUF (неверная сигнатура заголовка)."]
                    )
                }
                
                if FileManager.default.fileExists(atPath: destination.path) {
                    _ = try FileManager.default.replaceItemAt(destination, withItemAt: tempDestination)
                } else {
                    try FileManager.default.moveItem(at: tempDestination, to: destination)
                }
            } catch {
                try? FileManager.default.removeItem(at: tempDestination)
                copyError = error
            }
        }
        
        if let finalError = coordinationError ?? copyError {
            throw finalError
        }
    }
    
    private func humanReadableGGUFName(_ fileName: String) -> String {
        var name = fileName
        if let range = name.range(of: ".gguf", options: .caseInsensitive) {
            name = String(name[..<range.lowerBound])
        }
        let suffixes = ["-Q4_K_M", "-Q4_K_S", "-Q5_K_M", "-Q8_0", "-Q4_0", "-Q3_K_M", "-IQ4_XS", "-Instruct", "-instruct", "-it"]
        for suffix in suffixes {
            name = name.replacingOccurrences(of: suffix, with: "")
        }
        return name.replacingOccurrences(of: "-", with: " ")
    }
    
    private func refreshFilesList() {
        downloadedFiles = llmService.listDownloadedModels()
    }
    
    private func activateModel(fileName: String) {
        isLoadingModel = true
        loadingFileName = fileName
        Task {
            do {
                try await llmService.loadModel(fileName: fileName)
            } catch {
                statusAlertMessage = error.localizedDescription
            }
            isLoadingModel = false
            loadingFileName = nil
        }
    }
}

// MARK: - Компактные бейджи железа и совместимости
struct HardwareMetricPill: View {
    let icon: String
    let title: String
    let subtitle: String
    let color: Color
    
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundColor(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption)
                    .fontWeight(.bold)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(color.opacity(0.10))
        .cornerRadius(10)
    }
}

struct HardwareFitBadge: View {
    let level: HardwareFitLevel
    
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: level.iconName)
                .font(.system(size: 9, weight: .bold))
            Text(level.badgeTitle)
                .font(.caption2)
                .fontWeight(.semibold)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(level.color.opacity(0.15))
        .foregroundColor(level.color)
        .clipShape(Capsule())
    }
}

// MARK: - Шторка поиска и выбора GGUF-моделей из Hugging Face
struct HuggingFaceCatalogSheet: View {
    let hardware: DeviceHardwareInfo
    
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var llmService = LocalLLMService.shared
    
    @State private var searchQuery: String = ""
    @State private var repos: [HFModelRepo] = []
    @State private var isSearching: Bool = false
    @State private var searchError: String?
    
    @State private var expandedRepoId: String?
    @State private var filesByRepo: [String: [HFGGUFFile]] = [:]
    @State private var loadingRepoId: String?
    
    @State private var pendingRiskyFile: (file: HFGGUFFile, assessment: HardwareFitAssessment)?
    @State private var alertMessage: String?
    
    private let quickTags = ["Gemma-3", "Gemma-4", "Llama-3.2", "DeepSeek", "Phi-4", "Mistral"]
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Баннер активной загрузки, чтобы пользователь видел статус прямо в каталоге
                if llmService.downloadPhase != .idle {
                    HStack(spacing: 8) {
                        ProgressView()
                            .scaleEffect(0.8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(llmService.downloadPhase.statusTitle)
                                .font(.caption.bold())
                            if let name = llmService.downloadingFileName {
                                Text(name)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        if llmService.downloadPhase == .downloading {
                            Text("\(Int(llmService.downloadProgress * 100))%")
                                .font(.caption.monospacedDigit())
                        }
                        Button("Отмена", role: .destructive) {
                            llmService.cancelDownload()
                        }
                        .font(.caption)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(Color.blue.opacity(0.10))
                }
                
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.secondary)
                            TextField("Поиск GGUF (например Gemma-3 4B, Llama)...", text: $searchQuery)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.search)
                                .onSubmit {
                                    Task { await performSearch() }
                                }
                            if !searchQuery.isEmpty {
                                Button {
                                    searchQuery = ""
                                    Task { await performSearch() }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color(.secondarySystemBackground))
                        .cornerRadius(10)
                        
                        Button("Найти") {
                            Task { await performSearch() }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(quickTags, id: \.self) { tag in
                                Button(tag) {
                                    searchQuery = tag
                                    Task { await performSearch() }
                                }
                                .font(.caption)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(searchQuery.lowercased() == tag.lowercased() ? Color.blue.opacity(0.2) : Color(.secondarySystemBackground))
                                .foregroundColor(searchQuery.lowercased() == tag.lowercased() ? .blue : .primary)
                                .clipShape(Capsule())
                            }
                        }
                    }
                    
                    HStack {
                        Image(systemName: "cpu")
                            .font(.caption2)
                            .foregroundColor(.purple)
                        Text("\(hardware.formattedRAM) (\(hardware.formattedRAMBudget)) • Свободно \(hardware.formattedFreeDisk)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
                
                Divider()
                
                if isSearching && repos.isEmpty {
                    Spacer()
                    ProgressView("Ищем GGUF-модели на Hugging Face...")
                    Spacer()
                } else if let searchError, repos.isEmpty {
                    Spacer()
                    VStack(spacing: 10) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.largeTitle)
                            .foregroundColor(.orange)
                        Text(searchError)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        Button("Повторить") {
                            Task { await performSearch() }
                        }
                        .buttonStyle(.bordered)
                    }
                    Spacer()
                } else {
                    List {
                        ForEach(repos) { repo in
                            VStack(alignment: .leading, spacing: 8) {
                                Button {
                                    toggleRepo(repo)
                                } label: {
                                    HStack(alignment: .top, spacing: 10) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(repo.repoName)
                                                .font(.subheadline)
                                                .fontWeight(.semibold)
                                                .foregroundColor(.primary)
                                                .multilineTextAlignment(.leading)
                                            
                                            HStack(spacing: 10) {
                                                Text(repo.author)
                                                    .font(.caption2)
                                                    .foregroundColor(.secondary)
                                                Label(repo.formattedDownloads, systemImage: "arrow.down.circle")
                                                    .font(.caption2)
                                                    .foregroundColor(.secondary)
                                                Label("\(repo.likes)", systemImage: "heart")
                                                    .font(.caption2)
                                                    .foregroundColor(.secondary)
                                            }
                                        }
                                        Spacer()
                                        Image(systemName: expandedRepoId == repo.id ? "chevron.up" : "chevron.down")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .padding(.top, 4)
                                    }
                                }
                                .buttonStyle(.plain)
                                
                                if expandedRepoId == repo.id {
                                    if loadingRepoId == repo.id {
                                        HStack(spacing: 8) {
                                            ProgressView().scaleEffect(0.8)
                                            Text("Загружаем список .gguf файлов...")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                        .padding(.vertical, 6)
                                    } else if let files = filesByRepo[repo.id] {
                                        if files.isEmpty {
                                            Text("В репозитории нет подходящих одиночных .gguf файлов.")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                                .padding(.vertical, 4)
                                        } else {
                                            VStack(spacing: 8) {
                                                ForEach(files) { file in
                                                    HFFileRow(
                                                        file: file,
                                                        assessment: hardware.assess(
                                                            modelSizeBytes: file.sizeBytes,
                                                            fileName: file.fileName,
                                                            checkDisk: true
                                                        ),
                                                        isDownloaded: llmService.isModelDownloaded(file.fileName),
                                                        isAnyDownloading: llmService.downloadPhase != .idle
                                                    ) {
                                                        handleDownloadTap(file)
                                                    }
                                                }
                                            }
                                            .padding(.top, 4)
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Каталог Hugging Face")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Закрыть") {
                        dismiss()
                    }
                }
            }
            .task {
                if repos.isEmpty {
                    await performSearch()
                }
            }
            .alert(
                "Осторожно: модель может не влезть",
                isPresented: Binding(
                    get: { pendingRiskyFile != nil },
                    set: { if !$0 { pendingRiskyFile = nil } }
                )
            ) {
                Button("Всё равно скачать", role: .destructive) {
                    if let target = pendingRiskyFile?.file {
                        llmService.downloadModel(
                            fileName: target.fileName,
                            downloadURL: target.downloadURL,
                            expectedSizeBytes: target.sizeBytes
                        )
                        pendingRiskyFile = nil
                        dismiss()
                    }
                }
                Button("Отмена", role: .cancel) {
                    pendingRiskyFile = nil
                }
            } message: {
                Text(pendingRiskyFile?.assessment.warningMessage ?? "")
            }
            .alert("Каталог Hugging Face", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("ОК", role: .cancel) { alertMessage = nil }
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }
    
    private func performSearch() async {
        isSearching = true
        searchError = nil
        do {
            let results = try await HuggingFaceCatalogService.shared.searchGGUFRepos(query: searchQuery)
            repos = results
        } catch {
            searchError = APIErrorMapper.humanReadable(error)
        }
        isSearching = false
    }
    
    private func toggleRepo(_ repo: HFModelRepo) {
        if expandedRepoId == repo.id {
            expandedRepoId = nil
            return
        }
        expandedRepoId = repo.id
        if filesByRepo[repo.id] != nil { return }
        
        loadingRepoId = repo.id
        Task {
            do {
                let files = try await HuggingFaceCatalogService.shared.fetchGGUFFiles(repoId: repo.id)
                filesByRepo[repo.id] = files
            } catch {
                alertMessage = APIErrorMapper.humanReadable(error)
            }
            if loadingRepoId == repo.id {
                loadingRepoId = nil
            }
        }
    }
    
    private func handleDownloadTap(_ file: HFGGUFFile) {
        let assessment = hardware.assess(modelSizeBytes: file.sizeBytes, fileName: file.fileName, checkDisk: true)
        if assessment.level == .impossibleDisk {
            alertMessage = assessment.warningMessage
            return
        }
        if assessment.level == .impossibleRAM {
            pendingRiskyFile = (file, assessment)
            return
        }
        llmService.downloadModel(
            fileName: file.fileName,
            downloadURL: file.downloadURL,
            expectedSizeBytes: file.sizeBytes
        )
        dismiss()
    }
}

private struct HFFileRow: View {
    let file: HFGGUFFile
    let assessment: HardwareFitAssessment
    let isDownloaded: Bool
    let isAnyDownloading: Bool
    let onDownload: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(file.quantizationBadge)
                    .font(.caption2)
                    .fontWeight(.bold)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(Color.blue.opacity(0.14))
                    .foregroundColor(.blue)
                    .cornerRadius(6)
                
                Text(file.formattedSize)
                    .font(.caption)
                    .fontWeight(.semibold)
                
                HardwareFitBadge(level: assessment.level)
                
                Spacer()
                
                if isDownloaded {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                } else {
                    Button {
                        onDownload()
                    } label: {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.title3)
                            .foregroundColor(assessment.level == .impossibleDisk || isAnyDownloading ? .gray : .blue)
                    }
                    .buttonStyle(.plain)
                    .disabled(isAnyDownloading)
                }
            }
            
            Text(file.fileName)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
            
            if let warn = assessment.warningMessage {
                Text(warn)
                    .font(.caption2)
                    .foregroundColor(assessment.level.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(9)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(10)
    }
}
