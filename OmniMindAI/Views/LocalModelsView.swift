import SwiftUI

struct LocalModelsView: View {
    @StateObject private var llmService = LocalLLMService.shared
    @State private var alertMessage: String? = nil

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Image(systemName: llmService.isLoaded ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundColor(llmService.isLoaded ? .green : .secondary)
                        VStack(alignment: .leading) {
                            Text(llmService.isLoaded ? "Активна в памяти" : "Модель не загружена")
                                .font(.headline)
                            Text(llmService.loadedModelName ?? "Выберите скачанную модель ниже")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if llmService.isLoaded {
                            Button("Выгрузить") {
                                llmService.unloadModel()
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                        }
                    }
                } header: {
                    Text("Состояние Neural Engine / GPU")
                }

                Section {
                    ForEach(LocalModelPreset.presets) { preset in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(preset.name)
                                    .font(.headline)
                                Spacer()
                                Text(preset.sizeDescription)
                                    .font(.caption.bold())
                                    .foregroundColor(.indigo)
                            }

                            Text(preset.subtitle)
                                .font(.caption)
                                .foregroundColor(.secondary)

                            if llmService.downloadingModelID == preset.id {
                                VStack(alignment: .leading, spacing: 4) {
                                    ProgressView(value: llmService.downloadProgress)
                                    Text("Загрузка: \(Int(llmService.downloadProgress * 100))%")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            } else if llmService.isModelDownloaded(preset) {
                                HStack {
                                    Button {
                                        Task {
                                            do {
                                                try await llmService.loadModel(preset)
                                            } catch {
                                                alertMessage = error.localizedDescription
                                            }
                                        }
                                    } label: {
                                        Text(llmService.loadedModelName == preset.name ? "Загружена" : "Загрузить в ОЗУ")
                                            .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(llmService.loadedModelName == preset.name ? .green : .indigo)

                                    Button(role: .destructive) {
                                        llmService.deleteModel(preset)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(.bordered)
                                }
                            } else {
                                Button {
                                    Task {
                                        do {
                                            try await llmService.downloadModel(preset)
                                        } catch {
                                            alertMessage = error.localizedDescription
                                        }
                                    }
                                } label: {
                                    Label("Скачать GGUF с Hugging Face", systemImage: "arrow.down.circle.fill")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .disabled(llmService.isDownloading)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Каталог офлайн-моделей")
                } footer: {
                    Text("Модели хранятся локально на iPhone и работают полностью без интернета.")
                }
            }
            .navigationTitle("Локальные модели")
            .alert("Уведомление", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
                Button("ОК", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
        }
    }
}
