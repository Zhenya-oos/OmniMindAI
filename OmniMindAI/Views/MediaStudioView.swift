import SwiftUI
import AVKit
import Photos

struct MediaStudioView: View {
    @EnvironmentObject var appState: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isPromptFocused: Bool
    @State private var selectedTab: Int = 0 // 0 = Изображение, 1 = Видео
    @State private var savedAlertMessage: String?
    @State private var confirmPaidGeneration = false
    @State private var pendingDelete: StudioHistoryItem?
    
    private var model: String { selectedTab == 0 ? appState.selectedImageModel : appState.selectedVideoModel }
    private var ratios: [String] { MediaGenerationPolicy.ratios(model: model, video: selectedTab == 1) }
    private var ratioBinding: Binding<String> {
        Binding(get: { MediaGenerationPolicy.chosen(selectedTab == 0 ? appState.studioAspectRatio : appState.studioVideoRatio, from: ratios) }, set: { if selectedTab == 0 { appState.studioAspectRatio = $0 } else { appState.studioVideoRatio = $0 } })
    }
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Переключатель Фото / Видео
                    Picker("Тип медиа", selection: $selectedTab) {
                        Text("🖼 Изображение").tag(0)
                        Text("🎬 Видео").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .disabled(appState.isGeneratingMedia)
                    .onChange(of: selectedTab) { _, _ in
                        HapticSoundService.shared.select()
                    }
                    
                    // Активная модель из Настроек
                    HStack(spacing: 10) {
                        Image(systemName: "cpu")
                            .foregroundStyle(OmniTheme.neonHorizontalGradient)
                        Text(selectedTab == 0 ? "Модель: \(AnyModelCatalog.title(appState.selectedImageModel) ?? appState.selectedImageModel)" : "Модель: \(AnyModelCatalog.title(appState.selectedVideoModel) ?? appState.selectedVideoModel)")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.75))
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .oledCard(cornerRadius: 14)
                    
                    if selectedTab == 0 {
                        Picker("Модель изображения", selection: $appState.selectedImageModel) {
                            ForEach(MediaGenerationPolicy.merged(appState.availableImageModels, with: [appState.selectedImageModel]), id: \.self) { Text(AnyModelCatalog.title($0) ?? ModelBrandFormatter.format($0).shortModelName).tag($0) }
                        }.tint(OmniTheme.neonCyan).onChange(of: appState.selectedImageModel) { _, _ in appState.saveSettings() }.disabled(appState.isGeneratingMedia)
                    }
                    if selectedTab == 1 {
                        Picker("Видеомодель", selection: $appState.selectedVideoModel) {
                            ForEach(MediaGenerationPolicy.merged(appState.availableVideoModels, with: [appState.selectedVideoModel]), id: \.self) { Text(AnyModelCatalog.title($0) ?? ModelBrandFormatter.format($0).shortModelName).tag($0) }
                        }.tint(OmniTheme.neonCyan).onChange(of: appState.selectedVideoModel) { _, _ in appState.saveSettings() }.disabled(appState.isGeneratingMedia)
                    }
                    VStack(spacing: 12) {
                        Picker("Формат кадра", selection: ratioBinding) {
                            ForEach(ratios, id: \.self) { Text($0).tag($0) }
                        }
                        if selectedTab == 0 && model == MediaGenerationPolicy.gptImage {
                            Picker("Качество", selection: $appState.studioQuality) {
                                ForEach(["auto", "low", "medium", "high"], id: \.self) { Text($0).tag($0) }
                            }
                        }
                        if selectedTab == 1 && MediaGenerationPolicy.videos.contains(model) {
                            Picker("Длительность", selection: Binding(get: { MediaGenerationPolicy.chosen(appState.studioDuration, from: MediaGenerationPolicy.durations(model)) }, set: { appState.studioDuration = $0 })) {
                                ForEach(MediaGenerationPolicy.durations(model), id: \.self) { Text("\($0) с").tag($0) }
                            }
                            Picker("Разрешение", selection: Binding(get: { MediaGenerationPolicy.chosen(appState.studioResolution, from: MediaGenerationPolicy.resolutions(model)) }, set: { appState.studioResolution = $0 })) {
                                ForEach(MediaGenerationPolicy.resolutions(model), id: \.self) { Text($0).tag($0) }
                            }
                            if model == MediaGenerationPolicy.kling {
                                Toggle("Звук", isOn: Binding(get: { appState.studioAudio || appState.studioResolution == "4K" }, set: { appState.studioAudio = $0 })).disabled(appState.studioResolution == "4K")
                            }
                            Text(estimatedPrice ?? "Точная стоимость для этой комбинации не подтверждена.").font(.caption).foregroundStyle(.secondary)
                            Text("Платная генерация. Расширенные параметры API требуют проверки на реальном запросе.").font(.caption2).foregroundStyle(.secondary)
                        }
                    }.pickerStyle(.menu).tint(OmniTheme.neonCyan).padding(14).oledCard(cornerRadius: 14).disabled(appState.isGeneratingMedia)

                    // Поле ввода промпта
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Описание сцены (Промпт)")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.white.opacity(0.6))
                        
                        TextField("Опиши детально, что нужно сгенерировать...", text: $appState.studioPrompt, axis: .vertical)
                            .foregroundColor(.white)
                            .tint(OmniTheme.neonCyan)
                            .lineLimit(3...6)
                            .padding(14)
                            .oledCard(cornerRadius: 16, elevated: true)
                            .focused($isPromptFocused)
                    }
                    
                    // Неоновая кнопка запуска генерации
                    Button {
                        isPromptFocused = false
                        if MediaGenerationPolicy.images.contains(model) || MediaGenerationPolicy.videos.contains(model) { confirmPaidGeneration = true }
                        else { launchGeneration() }
                    } label: {
                        HStack(spacing: 8) {
                            if appState.isGeneratingMedia {
                                ProgressView()
                                    .tint(.white)
                                Text(appState.studioStatus.isEmpty ? "Генерация…" : appState.studioStatus)
                            } else {
                                Image(systemName: selectedTab == 0 ? "wand.and.stars" : "film")
                                Text(selectedTab == 0 ? "Сгенерировать фото" : "Сгенерировать видео")
                            }
                        }
                        .font(OmniTheme.roundedDisplay(16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(
                            canGenerate && !appState.isGeneratingMedia
                                ? AnyShapeStyle(OmniTheme.neonGradient)
                                : AnyShapeStyle(OmniTheme.elevatedCard),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                        .foregroundColor(canGenerate ? .white : .white.opacity(0.4))
                        .shadow(color: canGenerate ? OmniTheme.neonIndigo.opacity(0.35) : .clear, radius: 12, y: 4)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canGenerate || appState.isGeneratingMedia)
                    
                    // Ошибка API
                    if let error = appState.studioError {
                        Text("⚠️ \(error)")
                            .font(.caption)
                            .foregroundColor(.red)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(Color.red.opacity(0.3), lineWidth: 1)
                            )
                    }
                    
                    if let info = appState.studioResultInfo {
                        Text(info).font(.caption).foregroundStyle(.secondary)
                    }
                    // Результат: Сгенерированное изображение
                    if let image = appState.generatedImage {
                        VStack(spacing: 12) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .cornerRadius(18)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18)
                                        .stroke(OmniTheme.subtleBorder, lineWidth: 1)
                                )
                            
                            HStack(spacing: 12) {
                                Button {
                                    Task { await saveToPhotos(image: image) }
                                } label: {
                                    Label("В Галерею", systemImage: "square.and.arrow.down")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(OmniTheme.neonGradient, in: RoundedRectangle(cornerRadius: 12))
                                        .foregroundColor(.white)
                                }
                                .buttonStyle(.plain)
                                
                                ShareLink(item: Image(uiImage: image), preview: SharePreview("OmniMind AI Art", image: Image(uiImage: image))) {
                                    Label("Поделиться", systemImage: "square.and.arrow.up")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .oledCard(cornerRadius: 12, elevated: true)
                                        .foregroundColor(.white)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    
                    // Результат: Сгенерированное видео
                    if let videoURL = appState.generatedVideoURL {
                        VStack(spacing: 12) {
                            StudioVideoPlayer(url: videoURL).id(videoURL)
                                .frame(height: 260)
                                .cornerRadius(18)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18)
                                        .stroke(OmniTheme.subtleBorder, lineWidth: 1)
                                )
                            
                            Button { Task { await saveToPhotos(video: videoURL) } } label: {
                                Label("В Галерею", systemImage: "square.and.arrow.down")
                                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 11)
                                    .oledCard(cornerRadius: 12, elevated: true).foregroundColor(.white)
                            }.buttonStyle(.plain)
                            ShareLink(item: videoURL) {
                                Label("Сохранить или отправить видео", systemImage: "square.and.arrow.up")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(OmniTheme.neonGradient, in: RoundedRectangle(cornerRadius: 12))
                                    .foregroundColor(.white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if !appState.studioHistory.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("История медиа • на устройстве").font(.headline).foregroundStyle(.white)
                            ForEach(appState.studioHistory) { item in
                                HStack {
                                    Button {
                                        appState.openStudioHistory(item)
                                        selectedTab = item.isVideo ? 1 : 0
                                    } label: {
                                        Label(AnyModelCatalog.title(item.model) ?? item.model, systemImage: item.isVideo ? "film" : "photo")
                                            .lineLimit(1).foregroundStyle(.white)
                                    }.buttonStyle(.plain)
                                    Spacer()
                                    Text(item.createdAt, style: .date).font(.caption2).foregroundStyle(.secondary)
                                    Button(role: .destructive) { pendingDelete = item } label: { Image(systemName: "trash").foregroundStyle(.red) }.buttonStyle(.plain)
                                }.padding(.vertical, 4)
                            }
                        }.padding(14).oledCard(cornerRadius: 14).disabled(appState.isGeneratingMedia)
                    }
                }
                .padding(16)
            }
            .background(OmniTheme.oledBlack.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture {
                isPromptFocused = false
            }
            .navigationTitle("Медиа-студия")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Закрыть") {
                        HapticSoundService.shared.tap()
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Запустить платную генерацию?", isPresented: $confirmPaidGeneration, titleVisibility: .visible) {
                Button("Сгенерировать") { launchGeneration() }
                Button("Отмена", role: .cancel) {}
            } message: { Text(estimatedPrice ?? "Стоимость зависит от модели и настроек. При неизвестном статусе не повторяйте запрос без проверки.") }
            .confirmationDialog("Удалить медиа из локальной истории?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
                Button("Удалить", role: .destructive) { if let item = pendingDelete { appState.deleteStudioHistory(item) }; pendingDelete = nil }
                Button("Отмена", role: .cancel) { pendingDelete = nil }
            }
            .alert("Медиа-студия", isPresented: Binding(
                get: { savedAlertMessage != nil },
                set: { if !$0 { savedAlertMessage = nil } }
            )) {
                Button("ОК", role: .cancel) { savedAlertMessage = nil }
            } message: {
                Text(savedAlertMessage ?? "")
            }
        }
    }
    
    private func launchGeneration() {
        let video = selectedTab == 1
        Task { if video { await appState.createVideoInStudio() } else { await appState.createImageInStudio() } }
    }
    private var estimatedPrice: String? {
        guard selectedTab == 1, let cost = MediaGenerationPolicy.estimatedVideoCost(model: model, duration: appState.studioDuration, resolution: appState.studioResolution, audio: appState.studioAudio) else { return nil }
        return String(format: "Ориентир: $%.3f (без бонусов; тариф может измениться)", cost)
    }
    @MainActor private func saveToPhotos(image: UIImage? = nil, video: URL? = nil) async {
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard access == .authorized || access == .limited else { savedAlertMessage = "Разрешите добавление в Фото в настройках iOS."; return }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                if let image { PHAssetChangeRequest.creationRequestForAsset(from: image) }
                if let video { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: video) }
            }
            HapticSoundService.shared.success(); savedAlertMessage = "Медиа сохранено в Фото!"
        } catch { savedAlertMessage = "Не удалось сохранить: " + error.localizedDescription }
    }
    private var canGenerate: Bool {
        !appState.studioPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

private struct StudioVideoPlayer: View {
    @State private var player: AVPlayer
    init(url: URL) { _player = State(initialValue: AVPlayer(url: url)) }
    var body: some View { VideoPlayer(player: player).onDisappear { player.pause() } }
}
