import SwiftUI
import UniformTypeIdentifiers

struct LocalModelsView: View {
    @ObservedObject private var llmService = LocalLLMService.shared
    
    @State private var downloadedFiles: [String] = []
    @State private var isShowingFileImporter = false
    @State private var isImportingFile = false
    @State private var isLoadingModel = false
    @State private var loadingFileName: String?
    @State private var statusAlertMessage: String?
    @State private var modelToDelete: String?
    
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
                                Text(activeName)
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
                                    Text(fileName)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                        .lineLimit(2)
                                    
                                    Text("Размер: \(llmService.fileSizeLabel(for: fileName))")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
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
                            Label("Импортировать .gguf из «Файлов»", systemImage: "folder.badge.plus")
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
                    Text("Выбирай файл через вкладку «Обзор → На iPhone → Загрузки» или просто перетащи .gguf сюда из приложения «Файлы».")
                }
                
                // MARK: - 4. Каталог быстрой загрузки (Оптимизировано для iPhone 16 Pro Max)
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
            // Строго [.item] без [.data], чтобы iOS не блокировал неизвестное расширение .gguf
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    handleIncomingFile(url: url)
                case .failure(let error):
                    statusAlertMessage = "Не удалось открыть файл: \(error.localizedDescription)"
                }
            }
            // Поддержка Drag & Drop из приложения «Файлы»
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                guard let provider = providers.first else { return false }
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url {
                        DispatchQueue.main.async {
                            handleIncomingFile(url: url)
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
        guard url.pathExtension.lowercased() == "gguf" else {
            statusAlertMessage = "Выбери файл с расширением .gguf"
            return
        }
        
        isImportingFile = true
        let fileName = url.lastPathComponent
        
        Task.detached(priority: .userInitiated) {
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            
            do {
                let destination = await LocalLLMService.shared.modelsDirectory.appendingPathComponent(fileName)
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.copyItem(at: url, to: destination)
                
                await MainActor.run {
                    isImportingFile = false
                    refreshFilesList()
                    statusAlertMessage = "Модель «\(fileName)» успешно импортирована!"
                }
            } catch {
                await MainActor.run {
                    isImportingFile = false
                    statusAlertMessage = "Ошибка импорта: \(error.localizedDescription)"
                }
            }
        }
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
