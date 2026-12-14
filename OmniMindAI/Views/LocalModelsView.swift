import SwiftUI
import UniformTypeIdentifiers

struct LocalModelsView: View {
    @ObservedObject private var llmService = LocalLLMService.shared
    
    @State private var downloadedFiles: [String] = []
    @State private var isShowingFileImporter = false
    @State private var isImportingFile = false
    @State private var importProgressText: String = "Копирование..."
    @State private var isLoadingModel = false
    @State private var loadingFileName: String?
    @State private var statusAlertMessage: String?
    @State private var modelToDelete: String?
    
    private var allowedImportTypes: [UTType] {
        var types: [UTType] = [.item, .data, .content]
        if let ggufType = UTType(filenameExtension: "gguf") {
            types.insert(ggufType, at: 0)
        }
        return types
    }
    
    var body: some View {
        NavigationStack {
            List {
                // MARK: - 1. Статус активной модели в ОЗУ
                Section {
                    if llmService.isModelLoaded, let activeName = llmService.loadedModelName {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title2)
                                .foregroundColor(.green)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Активна в памяти (Metal GPU)")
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
                } header: {
                    Text("Состояние движка")
                }
                
                // MARK: - 2. Прогресс текущей загрузки или ошибка
                if llmService.isDownloading || llmService.downloadError != nil {
                    Section {
                        if llmService.isDownloading {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("Скачивание: \(llmService.downloadingFileName ?? "модель")")
                                        .font(.caption)
                                        .fontWeight(.medium)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(Int(llmService.downloadProgress * 100))%")
                                        .font(.caption)
                                        .monospacedDigit()
                                }
                                
                                ProgressView(value: llmService.downloadProgress)
                                
                                HStack {
                                    if llmService.totalMB > 0 {
                                        Text(String(format: "%.0f / %.0f МБ", llmService.downloadedMB, llmService.totalMB))
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    } else {
                                        Text(String(format: "Скачано: %.0f МБ", llmService.downloadedMB))
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Button("Отменить", role: .destructive) {
                                        llmService.cancelDownload()
                                    }
                                    .font(.caption)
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
                
                // MARK: - 3. Модели на устройстве (Запуск и Удаление)
                Section {
                    if downloadedFiles.isEmpty {
                        Text("На устройстве пока нет скачанных .gguf файлов.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(downloadedFiles, id: \.self) { fileName in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(humanReadableGGUFName(fileName))
                                        .font(.subheadline)
                                        .fontWeight(.semibold)
                                        .lineLimit(1)
                                    
                                    Text("\(fileName) • \(llmService.fileSizeLabel(for: fileName))")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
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
                                        activateModel(fileName: fileName)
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
                            .padding(.vertical, 2)
                        }
                    }
                    
                    Button {
                        isShowingFileImporter = true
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
                    Text("Выбирай скачанный файл через «Обзор → На iPhone → Загрузки» или перетащи .gguf прямо в это окно.")
                }
                
                // MARK: - 4. Каталог быстрой загрузки
                Section {
                    ForEach(LocalModelPreset.presets) { preset in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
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
                            
                            if llmService.isModelDownloaded(preset.fileName) {
                                Label("Уже скачана", systemImage: "checkmark.circle")
                                    .font(.caption)
                                    .foregroundColor(.green)
                            } else {
                                Button {
                                    llmService.downloadModel(preset: preset)
                                } label: {
                                    Label("Скачать модель", systemImage: "arrow.down.circle.fill")
                                        .font(.subheadline)
                                }
                                .disabled(llmService.isDownloading)
                                .padding(.top, 2)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Рекомендуемые модели (Hugging Face)")
                }
            }
            .navigationTitle("Локальные модели")
            .onAppear {
                refreshFilesList()
            }
            .onChange(of: llmService.isDownloading) { _, downloading in
                if !downloading {
                    refreshFilesList()
                }
            }
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: allowedImportTypes,
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else {
                        statusAlertMessage = "Файл не был выбран."
                        return
                    }
                    handleIncomingFile(url: url)
                case .failure(let error):
                    statusAlertMessage = "Не удалось открыть окно выбора файла: \(error.localizedDescription)"
                }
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
                    }
                    modelToDelete = nil
                }
                Button("Отмена", role: .cancel) {
                    modelToDelete = nil
                }
            } message: {
                Text("Файл \(modelToDelete ?? "") будет удалён из памяти iPhone.")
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
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            
            let destinationDir = await LocalLLMService.shared.modelsDirectory
            do {
                try FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)
            } catch {
                await MainActor.run {
                    isImportingFile = false
                    importProgressText = "Копирование..."
                    statusAlertMessage = "Не удалось подготовить папку моделей: \(error.localizedDescription)"
                }
                return
            }
            
            let destination = destinationDir.appendingPathComponent(cleanFileName)
            let tempDestination = destinationDir.appendingPathComponent(".\(UUID().uuidString).importing")
            
            var coordinationError: NSError?
            var copyError: Error?
            
            let coordinator = NSFileCoordinator()
            coordinator.coordinate(readingItemAt: url, options: [.withoutChanges], error: &coordinationError) { coordinatedURL in
                do {
                    if FileManager.default.fileExists(atPath: tempDestination.path) {
                        try FileManager.default.removeItem(at: tempDestination)
                    }
                    
                    let resourceValues = try? coordinatedURL.resourceValues(forKeys: [.fileSizeKey])
                    let totalBytes = Int64(resourceValues?.fileSize ?? 0)
                    
                    guard let inputStream = InputStream(url: coordinatedURL) else {
                        throw NSError(
                            domain: "OmniMindImport",
                            code: 1,
                            userInfo: [NSLocalizedDescriptionKey: "Система iOS не разрешила чтение файла. Убедись, что файл полностью загружен на iPhone (не в облаке iCloud)."]
                        )
                    }
                    
                    guard FileManager.default.createFile(atPath: tempDestination.path, contents: nil),
                          let outputStream = OutputStream(url: tempDestination, append: false) else {
                        throw NSError(
                            domain: "OmniMindImport",
                            code: 2,
                            userInfo: [NSLocalizedDescriptionKey: "Не удалось создать файл в памяти приложения. Проверь свободное место на iPhone."]
                        )
                    }
                    
                    inputStream.open()
                    outputStream.open()
                    defer {
                        inputStream.close()
                        outputStream.close()
                    }
                    
                    let bufferSize = 4 * 1024 * 1024 // 4 МБ за проход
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
                        
                        // Сохраняем первые 4 байта для проверки магической сигнатуры GGUF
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
                                Task { @MainActor in
                                    importProgressText = "Копирование: \(percent)%"
                                }
                            }
                        } else {
                            let copiedMB = copiedBytes / (1024 * 1024)
                            Task { @MainActor in
                                importProgressText = "Скопировано: \(copiedMB) МБ..."
                            }
                        }
                    }
                    
                    // Проверка непустого файла и совпадения размера
                    guard copiedBytes > 1024 else {
                        try? FileManager.default.removeItem(at: tempDestination)
                        throw NSError(
                            domain: "OmniMindImport",
                            code: 5,
                            userInfo: [NSLocalizedDescriptionKey: "Файл оказался пустым (0 Б). Возможно, он ещё не докачался из браузера или iCloud."]
                        )
                    }
                    
                    if totalBytes > 0 && copiedBytes != totalBytes {
                        try? FileManager.default.removeItem(at: tempDestination)
                        throw NSError(
                            domain: "OmniMindImport",
                            code: 6,
                            userInfo: [NSLocalizedDescriptionKey: "Файл скопировался не полностью (\(copiedBytes) из \(totalBytes) Б). Проверь свободное место на iPhone."]
                        )
                    }
                    
                    // Проверка сигнатуры GGUF ("GGUF" = 0x47, 0x47, 0x55, 0x46)
                    let ggufMagic: [UInt8] = [0x47, 0x47, 0x55, 0x46]
                    guard headerBytes == ggufMagic else {
                        try? FileManager.default.removeItem(at: tempDestination)
                        throw NSError(
                            domain: "OmniMindImport",
                            code: 7,
                            userInfo: [NSLocalizedDescriptionKey: "Файл повреждён или не является настоящей моделью GGUF (неверная сигнатура заголовка)."]
                        )
                    }
                    
                    // Атомарная замена существующего файла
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
            
            await MainActor.run {
                isImportingFile = false
                importProgressText = "Копирование..."
                if let finalError = coordinationError ?? copyError {
                    statusAlertMessage = "Не удалось импортировать модель: \(finalError.localizedDescription)"
                } else {
                    refreshFilesList()
                    statusAlertMessage = "Модель «\(humanReadableGGUFName(cleanFileName))» успешно добавлена!"
                }
            }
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
