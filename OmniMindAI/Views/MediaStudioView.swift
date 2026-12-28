import SwiftUI
import AVKit
import Photos

struct MediaStudioView: View {
    @EnvironmentObject var appState: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isPromptFocused: Bool
    @State private var savedAlertMessage: String?
    @State private var confirmPaidGeneration = false
    @State private var pendingDelete: StudioHistoryItem?
    @State private var videoFullscreen = false
    
    private var model: String { appState.selectedImageModel }
    private var ratios: [String] { MediaGenerationPolicy.ratios(model: model, video: false) }
    private var ratioBinding: Binding<String> {
        Binding(get: { MediaGenerationPolicy.chosen(appState.studioAspectRatio, from: ratios) }, set: { appState.studioAspectRatio = $0 })
    }
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Активная модель из Настроек
                    HStack(spacing: 10) {
                        Image(systemName: "cpu")
                            .foregroundStyle(OmniTheme.neonHorizontalGradient)
                        Text("Модель: \(AnyModelCatalog.title(appState.selectedImageModel) ?? appState.selectedImageModel)")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.75))
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .oledCard(cornerRadius: 14)
                    
                    Group {
                        Picker("Модель изображения", selection: $appState.selectedImageModel) {
                            ForEach(MediaGenerationPolicy.merged(appState.availableImageModels, with: [appState.selectedImageModel]), id: \.self) { Text(AnyModelCatalog.title($0) ?? ModelBrandFormatter.format($0).shortModelName).tag($0) }
                        }.tint(OmniTheme.neonCyan).onChange(of: appState.selectedImageModel) { _, _ in appState.saveSettings() }.disabled(appState.isGeneratingMedia)
                    }
                    VStack(spacing: 12) {
                        Picker("Формат кадра", selection: ratioBinding) {
                            ForEach(ratios, id: \.self) { Text($0).tag($0) }
                        }
                        if MediaGenerationPolicy.qualities(model: model).count > 1 {
                            Picker("Качество", selection: Binding(get: { MediaGenerationPolicy.chosen(appState.studioQuality, from: MediaGenerationPolicy.qualities(model: model)) }, set: { appState.studioQuality = $0 })) {
                                ForEach(MediaGenerationPolicy.qualities(model: model), id: \.self) { Text($0).tag($0) }
                            }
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
                        if AnyModelCatalog.isImageRoute(model) { confirmPaidGeneration = true }
                        else { launchGeneration() }
                    } label: {
                        HStack(spacing: 8) {
                            if appState.isGeneratingMedia {
                                ProgressView()
                                    .tint(.white)
                                Text(appState.studioStatus.isEmpty ? "Генерация…" : appState.studioStatus)
                            } else {
                                Image(systemName: "wand.and.stars")
                                Text("Сгенерировать фото")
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
                        if let data = appState.generatedImageData {
                            ChatImagePreview(data: data, image: image, fileName: "Omni.png")
                        }
                    }
                    if let videoURL = appState.generatedVideoURL {
                        StudioVideoPlayer(url: videoURL).id(videoURL)
                            .frame(height: 260).cornerRadius(18)
                            .overlay(alignment: .topTrailing) {
                                videoActions(videoURL, includeFullscreen: true).padding(8)
                            }
                            .fullScreenCover(isPresented: $videoFullscreen) {
                                ZStack(alignment: .top) {
                                    Color.black.ignoresSafeArea()
                                    StudioVideoPlayer(url: videoURL)
                                    HStack {
                                        Button { videoFullscreen = false } label: { videoIcon("xmark") }
                                        Spacer()
                                        videoActions(videoURL, includeFullscreen: false)
                                    }.padding(16)
                                }.preferredColorScheme(.dark)
                            }
                    }
                    if !appState.studioHistory.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("История медиа • на устройстве").font(.headline).foregroundStyle(.white)
                            ForEach(appState.studioHistory) { item in
                                HStack {
                                    Button {
                                        appState.openStudioHistory(item)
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
    
    private func videoIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 36, height: 36).background(Color.black.opacity(0.5), in: Circle())
    }
    private func videoActions(_ url: URL, includeFullscreen: Bool) -> some View {
        HStack(spacing: 5) {
            if includeFullscreen {
                Button { videoFullscreen = true } label: { videoIcon("arrow.up.left.and.arrow.down.right") }.accessibilityLabel("На весь экран")
            }
            Button { Task { await saveToPhotos(video: url) } } label: { videoIcon("square.and.arrow.down") }.accessibilityLabel("Сохранить в Фото")
            ShareLink(item: url) { videoIcon("square.and.arrow.up") }.accessibilityLabel("Поделиться")
        }.padding(3).background(.ultraThinMaterial, in: Capsule())
    }
    private func launchGeneration() {
        Task { await appState.createImageInStudio() }
    }
    private var estimatedPrice: String? {
        guard let amount = MediaGenerationPolicy.estimatedImageTokens(model: model, ratio: ratioBinding.wrappedValue, quality: appState.studioQuality) else { return nil }
        return "Оценка по каталогу: " + amount.formatted(.number.precision(.fractionLength(0))) + " токенов баланса AnyModel за изображение. Фактическое списание определяет API."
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
