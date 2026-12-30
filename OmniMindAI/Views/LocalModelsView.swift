import SwiftUI
import UniformTypeIdentifiers

struct LocalModelsView: View {
    @ObservedObject private var llmService = LocalLLMService.shared
    @Environment(\.dismiss) private var dismiss
    
    @State private var hardware = DeviceHardwareInfo.current()
    @State private var downloadedFiles: [String] = []
    @State private var visionProjectors: [String] = []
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
                PerformanceLab(service: llmService)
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
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.white)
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
                            color: OmniTheme.neonViolet
                        )
                        HardwareMetricPill(
                            icon: "internaldrive",
                            title: hardware.formattedFreeDisk,
                            subtitle: "свободно на диске",
                            color: hardware.freeDiskGB < 3.0 ? .red : OmniTheme.neonCyan
                        )
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text("Состояние движка и железо iPhone")
                }
                .listRowBackground(OmniTheme.graphiteCard)
                
                Section {
                    Text(llmService.visionRuntimeAvailable ? "Для анализа фото нужны мультимодальная модель, её шаблон чата и совместимый проектор." : "В этой сборке libmtmd недоступен. Локальное зрение требует совместимой llama.xcframework.")
                        .font(.caption).foregroundColor(.secondary)
                    if let model = llmService.loadedModelName {
                        Picker("Визуальный проектор", selection: Binding<String>(get: { llmService.assignedProjector(for: model) ?? "" }, set: { llmService.assignProjector($0.isEmpty ? nil : $0, to: model) })) {
                            Text("Не выбран").tag("")
                            ForEach(visionProjectors, id: \.self) { Text($0).tag($0) }
                        }.disabled(llmService.isGenerating)
                        if let projector = llmService.assignedProjector(for: model) {
                            let estimate = llmService.visionMemoryEstimate(model: model, projector: projector)
                            Text(String(format: "Оценка ОЗУ: %.2f / %.2f ГБ (безопасный бюджет)", estimate.required / 1e9, estimate.budget / 1e9)).font(.caption).foregroundStyle(estimate.required < estimate.budget ? Color.secondary : Color.orange)
                        } else {
                            ProjectorDownloadOptions(model: model)
                        }
                        if let status = llmService.projectorStatus { Text(status).font(.caption2).foregroundStyle(.secondary) }
                        Text("Выбирайте только mmproj для этой же модели из того же репозитория. Совместимость проверяется при запуске. Импорт из Файлов также поддерживается.")
                            .font(.caption2).foregroundColor(.secondary)
                    }
                    ForEach(visionProjectors, id: \.self) { file in
                        HStack {
                            Text(file).font(.caption).lineLimit(2)
                            Spacer()
                            Text(llmService.fileSizeLabel(for: file)).font(.caption2).foregroundColor(.secondary)
                            Button(role: .destructive) { modelToDelete = file } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                        }
                    }
                } header: { Text("Локальное зрение / mmproj") }
                .listRowBackground(OmniTheme.graphiteCard)

                // MARK: - 2. Прогресс текущей загрузки
                if llmService.downloadPhase != .idle || llmService.downloadError != nil {
                    Section {
                        if llmService.downloadPhase != .idle {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    if llmService.downloadPhase == .connecting || llmService.downloadPhase == .verifying {
                                        ProgressView()
                                            .tint(OmniTheme.neonCyan)
                                            .scaleEffect(0.8)
                                    }
                                    Text(downloadHeaderTitle)
                                        .font(.caption.weight(.medium))
                                        .foregroundColor(.white)
                                        .lineLimit(1)
                                    Spacer()
                                    if llmService.downloadPhase == .downloading {
                                        Text("\(Int(llmService.downloadProgress * 100))%")
                                            .font(.caption.monospacedDigit())
                                            .foregroundColor(OmniTheme.neonCyan)
                                    }
                                }
                                
                                if llmService.downloadPhase == .downloading {
                                    ProgressView(value: llmService.downloadProgress)
                                        .tint(OmniTheme.neonCyan)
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
                    .listRowBackground(OmniTheme.graphiteCard)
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
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        
                                        HStack(spacing: 6) {
                                            Text(llmService.fileSizeLabel(for: fileName))
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                            HardwareFitBadge(level: assessment.level)
                                        }
                                    }
                                    
                                    Spacer()
                                    
                                    if llmService.isModelLoaded && llmService.loadedModelName == fileName {
                                        Text("Активна")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(Color.green.opacity(0.18))
                                            .foregroundColor(.green)
                                            .cornerRadius(8)
                                    } else if isLoadingModel && loadingFileName == fileName {
                                        ProgressView().tint(OmniTheme.neonCyan)
                                    } else {
                                        Button("Загрузить") {
                                            HapticSoundService.shared.tap()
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
                                        .tint(OmniTheme.neonIndigo)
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
                                
                                if assessment.level == .impossibleRAM || assessment.level == .unsupported, let warn = assessment.warningMessage {
                                    Text(warn)
                                        .font(.caption2)
                                        .foregroundColor(.red)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    
                    Button {
                        HapticSoundService.shared.tap()
                        openNativeGGUFPicker()
                    } label: {
                        HStack {
                            Label(
                                isImportingFile ? importProgressText : "Импортировать .gguf из «Файлов»",
                                systemImage: "folder.badge.plus"
                            )
                            .foregroundColor(OmniTheme.neonCyan)
                            if isImportingFile {
                                Spacer()
                                ProgressView().tint(OmniTheme.neonCyan)
                            }
                        }
                    }
                    .disabled(isImportingFile)
                } header: {
                    Text("Установленные модели (\(downloadedFiles.count))")
                } footer: {
                    Text("Нативный выбор без лишнего копирования в ОЗУ (asCopy: false) — безопасно для файлов на несколько гигабайт.")
                }
                .listRowBackground(OmniTheme.graphiteCard)
                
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
                                    .foregroundColor(.white)
                                Spacer()
                                Text(preset.sizeLabel)
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(OmniTheme.neonCyan.opacity(0.16))
                                    .foregroundColor(OmniTheme.neonCyan)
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
                                    HapticSoundService.shared.tap()
                                    requestDownload(
                                        fileName: preset.fileName,
                                        url: preset.downloadURL,
                                        sizeBytes: preset.estimatedSizeBytes,
                                        assessment: assessment
                                    )
                                } label: {
                                    Label("Скачать модель", systemImage: "arrow.down.circle.fill")
                                        .font(.subheadline)
                                        .foregroundStyle(OmniTheme.neonHorizontalGradient)
                                }
                                .disabled(llmService.downloadPhase != .idle)
                                .padding(.top, 2)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    
                    Button {
                        HapticSoundService.shared.tap()
                        isShowingHFCatalog = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass.circle.fill")
                                .font(.title2)
                                .foregroundStyle(OmniTheme.neonGradient)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Поиск в каталоге Hugging Face")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.white)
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
                .listRowBackground(OmniTheme.graphiteCard)
            }
            .scrollContentBackground(.hidden)
            .background(OmniTheme.oledBlack.ignoresSafeArea())
            .navigationTitle("Локальные модели")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Закрыть") {
                        HapticSoundService.shared.tap()
                        dismiss()
                    }
                }
            }
            .onAppear {
                refreshFilesList()
                hardware = DeviceHardwareInfo.current()
            }
            .onChange(of: llmService.projectorRevision) { _, _ in refreshFilesList() }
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
                    .preferredColorScheme(.dark)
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
        if assessment.level == .impossibleDisk || assessment.level == .unsupported || assessment.level == .component {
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
    
    // MARK: - Потоковое фоновое копирование .gguf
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
                    HapticSoundService.shared.success()
                    statusAlertMessage = "Модель «\(humanReadableGGUFName(cleanFileName))» успешно добавлена!"
                case .failure(let error):
                    HapticSoundService.shared.error()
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
        ModelBrandFormatter.format(fileName).shortModelName
    }
    
    private func refreshFilesList() {
        downloadedFiles = llmService.listDownloadedModels().filter { !GGUFFilePolicy.isProjector($0) }
        visionProjectors = llmService.projectorFiles()
    }
    
    private func activateModel(fileName: String) {
        isLoadingModel = true
        loadingFileName = fileName
        Task {
            do {
                try await llmService.loadModel(fileName: fileName)
                HapticSoundService.shared.success()
            } catch {
                HapticSoundService.shared.error()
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
                    .font(.caption.bold())
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(color.opacity(0.12))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(color.opacity(0.25), lineWidth: 1)
        )
        .cornerRadius(10)
    }
}

struct HardwareFitBadge: View {
    let level: HardwareFitLevel
    
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: level.iconName)
                .font(.system(size: 9, weight: .bold))
            Text(LocalizedStringKey(level.badgeTitle))
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(level.color.opacity(0.16))
        .foregroundColor(level.color)
        .clipShape(Capsule())
    }
}

// MARK: - Шторка поиска и выбора GGUF-моделей из Hugging Face (OLED)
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
                if llmService.downloadPhase != .idle {
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(OmniTheme.neonCyan)
                            .scaleEffect(0.8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(llmService.downloadPhase.statusTitle)
                                .font(.caption.bold())
                                .foregroundColor(.white)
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
                                .foregroundColor(OmniTheme.neonCyan)
                        }
                        Button("Отмена", role: .destructive) {
                            llmService.cancelDownload()
                        }
                        .font(.caption)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(OmniTheme.neonCyan.opacity(0.12))
                }
                
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.secondary)
                            TextField("Поиск GGUF (например Gemma-3 4B, Llama)...", text: $searchQuery)
                                .foregroundColor(.white)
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
                        .oledCard(cornerRadius: 12, elevated: true)
                        
                        Button("Найти") {
                            Task { await performSearch() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(OmniTheme.neonIndigo)
                        .controlSize(.small)
                    }
                    
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(quickTags, id: \.self) { tag in
                                let active = searchQuery.lowercased() == tag.lowercased()
                                Button(tag) {
                                    HapticSoundService.shared.select()
                                    searchQuery = tag
                                    Task { await performSearch() }
                                }
                                .font(.caption)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(active ? OmniTheme.neonCyan.opacity(0.20) : OmniTheme.graphiteCard)
                                .foregroundColor(active ? OmniTheme.neonCyan : .white.opacity(0.85))
                                .overlay(Capsule().stroke(active ? OmniTheme.neonCyan.opacity(0.6) : OmniTheme.subtleBorder, lineWidth: 1))
                                .clipShape(Capsule())
                            }
                        }
                    }
                    
                    HStack {
                        Image(systemName: "cpu")
                            .font(.caption2)
                            .foregroundColor(OmniTheme.neonViolet)
                        Text("\(hardware.formattedRAM) (\(hardware.formattedRAMBudget)) • Свободно \(hardware.formattedFreeDisk)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
                
                Divider().background(OmniTheme.subtleBorder)
                
                if isSearching && repos.isEmpty {
                    Spacer()
                    ProgressView("Ищем GGUF-модели на Hugging Face...")
                        .tint(OmniTheme.neonCyan)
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
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundColor(.white)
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
                                            ProgressView().scaleEffect(0.8).tint(OmniTheme.neonCyan)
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
                                                        isDownloaded: llmService.isModelDownloaded(GGUFFilePolicy.isProjector(file.fileName) ? llmService.projectorFilename(for: file) : file.fileName),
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
                            .listRowBackground(OmniTheme.graphiteCard)
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .listStyle(.plain)
                }
            }
            .background(OmniTheme.oledBlack.ignoresSafeArea())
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
                        llmService.rememberRepo(target.repoId, for: target.fileName)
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
        if GGUFFilePolicy.isProjector(file.fileName) {
            llmService.downloadProjector(file); dismiss(); return
        }
        let assessment = hardware.assess(modelSizeBytes: file.sizeBytes, fileName: file.fileName, checkDisk: true)
        if assessment.level == .impossibleDisk || assessment.level == .unsupported || assessment.level == .component {
            alertMessage = assessment.warningMessage
            return
        }
        if assessment.level == .impossibleRAM {
            pendingRiskyFile = (file, assessment)
            return
        }
        llmService.rememberRepo(file.repoId, for: file.fileName)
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
                    .font(.caption2.bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(OmniTheme.neonCyan.opacity(0.16))
                    .foregroundColor(OmniTheme.neonCyan)
                    .cornerRadius(6)
                
                Text(file.formattedSize)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
                
                HardwareFitBadge(level: assessment.level)
                
                Spacer()
                
                if isDownloaded {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                } else {
                    Button {
                        HapticSoundService.shared.tap()
                        onDownload()
                    } label: {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.title3)
                            .foregroundColor(assessment.level == .impossibleDisk || assessment.level == .unsupported || (assessment.level == .component && !GGUFFilePolicy.isProjector(file.fileName)) || isAnyDownloading ? .gray : OmniTheme.neonCyan)
                    }
                    .buttonStyle(.plain)
                    .disabled(isAnyDownloading || assessment.level == .impossibleDisk || assessment.level == .unsupported || (assessment.level == .component && !GGUFFilePolicy.isProjector(file.fileName)))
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
        .padding(10)
        .oledCard(cornerRadius: 12, elevated: true)
    }
}


private struct ProjectorDownloadOptions: View {
    let model: String
    @ObservedObject private var engine = LocalLLMService.shared

    var body: some View {
        Group {
            Button(engine.findingProjector ? "Поиск…" : "Найти mmproj") {
                Task { await engine.autoProjector(for: model) }
            }
            ForEach(engine.projectorChoices) { file in
                let saved = engine.isModelDownloaded(engine.projectorFilename(for: file))
                let estimate = GGUFFilePolicy.visionMemory(model: engine.fileSizeBytes(for: model) ?? 0,
                    projector: file.sizeBytes, physical: ProcessInfo.processInfo.physicalMemory)
                Button {
                    engine.downloadProjector(file, for: model)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(saved ? "Подключить" : "Скачать и подключить · \(file.formattedSize)",
                              systemImage: saved ? "link" : "arrow.down.circle")
                        Text(file.path).font(.caption).foregroundStyle(.secondary)
                        if file.sizeBytes > 0 {
                            Text(String(format: "Модель и проектор · около %.2f ГБ ОЗУ", estimate.required / 1e9))
                                .font(.caption2).foregroundColor(estimate.required < estimate.budget ? .secondary : .orange)
                        }
                    }
                }
                .buttonStyle(.borderless)
            }
        }
        .disabled(engine.isDownloading || engine.isGenerating || engine.findingProjector)
    }
}

private struct PerformanceLab: View {
    @ObservedObject var service: LocalLLMService
    @State private var test: Task<Void, Never>?
    @State private var failure: String?
    var body: some View {
        Section("Производительность") {
            Picker("Профиль", selection: Binding<Int>(
                get: { service.economy ? 0 : (service.extendedHistory ? 2 : 1) },
                set: { service.economy = $0 == 0; service.extendedHistory = $0 == 2 }
            )) {
                Text("Экономный").tag(0)
                Text("Баланс").tag(1)
                Text("Длинный контекст").tag(2)
            }.disabled(service.isGenerating)
            Text("Профили сохраняют до 4, 6 или 12 последних сообщений в текстовом запросе. При нагреве или энергосбережении приложение сокращает контекст и разрешение фото.")
                .font(.caption).foregroundStyle(.secondary)
            if let seconds = service.lastLoadSeconds {
                Text(String(format: "Последняя загрузка модели · %.2f с", seconds))
            }
            if let test {
                Button("Остановить тест", role: .cancel) { test.cancel(); service.stopGeneration() }
            } else {
                Button("Запустить тест на устройстве") {
                    failure = nil
                    test = Task { @MainActor in
                        defer { test = nil }
                        do { try await service.benchmark() }
                        catch { if !Task.isCancelled { failure = error.localizedDescription } }
                    }
                }.disabled(!service.isModelLoaded || service.isGenerating)
            }
            Text("Одинаковый вопрос о восьми планетах в чистом контексте. Без сети, профиля и записи в чат.").font(.caption)
            if let failure { Text(failure).foregroundStyle(.red) }
            if let result = service.lastPerformance {
                Text(result).monospacedDigit().textSelection(.enabled)
                Text("Первый текст отсчитывается до передачи видимого фрагмента в чат. Скорость измеряется между первым и последним токенами. Footprint и резидентная память — разные оценки процесса, их нельзя складывать. Замеры могут пропустить пики.").font(.caption).foregroundStyle(.secondary)
            }
            if !service.measurements.isEmpty {
                DisclosureGroup("История замеров на устройстве") {
                    ForEach(Array(service.measurements.enumerated()), id: \.offset) { row in
                        Text(row.element).monospacedDigit().textSelection(.enabled)
                    }
                    Button("Очистить замеры", role: .destructive) { service.clearMeasurements() }
                }
            }
        }.font(.footnote)
        .onDisappear { if let test { test.cancel(); service.stopGeneration() } }
    }
}
