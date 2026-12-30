import SwiftUI
import AVKit
import Photos
import ImageIO

struct MediaStudioView: View {
    @EnvironmentObject var appState: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isPromptFocused: Bool
    @State private var savedAlertMessage: String?
    @State private var confirmPaidGeneration = false
    @State private var pendingDelete: StudioHistoryItem?
    @State private var videoFullscreen = false
    
    private var model: String { appState.selectedImageModel }
    private var ratios: [String] { MediaGenerationPolicy.merged(MediaGenerationPolicy.ratios(model:model,video:false),with:[appState.studioAspectRatio]) }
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

                    Menu("Добавить стиль к описанию") {
                        ForEach(["Документальная съёмка","Кинематографический свет","Научная иллюстрация","Акварель","Минимализм"],id:\.self) { style in
                            Button(style) { appState.studioPrompt += "\nСтиль — " + style + "." }
                        }
                    }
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
                    
                    let options = MediaGenerationPolicy.chatImageSettings(appState.studioPrompt,previous:nil,model:model,ratio:appState.studioAspectRatio,quality:appState.studioQuality)
                    Text("Для этого запроса · \(options.ratio) · \(options.quality)").font(.caption).foregroundStyle(.secondary)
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
                            Menu("Обрезать по центру и сохранить копию") {
                                Button("1:1") { appState.cropStudioImage(to:1) }
                                Button("16:9") { appState.cropStudioImage(to:16.0/9) }
                                Button("9:16") { appState.cropStudioImage(to:9.0/16) }
                            }.disabled(appState.isGeneratingMedia)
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
                        StudioGallery(appState:appState, pendingDelete:$pendingDelete)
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
        let chosen = MediaGenerationPolicy.chatImageSettings(appState.studioPrompt,previous:nil,model:model,ratio:ratioBinding.wrappedValue,quality:appState.studioQuality)
        guard let amount = MediaGenerationPolicy.estimatedImageTokens(model: model, ratio: chosen.ratio, quality: chosen.quality) else { return nil }
        return chosen.ratio + " · " + chosen.quality + ". Оценка по каталогу: " + amount.formatted(.number.precision(.fractionLength(0))) + " токенов баланса AnyModel за изображение. Фактическое списание определяет API."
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

private struct StudioGallery: View {
    @ObservedObject var appState: AppViewModel
    @Binding var pendingDelete: StudioHistoryItem?
    @State private var favorites = false
    var body: some View {
        LazyVStack(alignment:.leading,spacing:15) {
            Text("Галерея на устройстве").font(.headline)
            Text("Изображения из чатов и студии сохраняются здесь вместе с описанием. Удаление чата не удаляет копию в галерее.").font(.caption).foregroundStyle(.secondary)
            Toggle("Только избранное",isOn:$favorites)
            ForEach(appState.studioHistory.filter { !favorites || $0.favorite == true }) { item in
                HStack {
                    Button { appState.openStudioHistory(item) } label: {
                        HStack(alignment:.center) {
                            StudioPreview(url:appState.mediaURL(item),video:item.isVideo,side:CGFloat(appState.releaseCatalog.galleryPreviewSize))
                            VStack(alignment:.leading,spacing:4) {
                                Text(AnyModelCatalog.title(item.model) ?? item.model).lineLimit(1)
                                Text(item.createdAt,style:.date)
                                Text([item.ratio,item.quality].compactMap { $0 }.joined(separator:" · "))
                            }.font(.caption)
                        }
                    }.buttonStyle(.plain)
                    Spacer()
                    Button { appState.favoriteMedia(item) } label: {
                        Image(systemName:item.favorite == true ? "heart.fill" : "heart")
                    }.accessibilityLabel("Избранное")
                    Menu {
                        if let prompt = item.prompt {
                            Button("Вставить запрос и параметры") {
                                appState.studioPrompt = prompt
                                if let ratio = item.ratio { appState.studioAspectRatio = ratio }
                                if let quality = item.quality { appState.studioQuality = quality }
                            }
                            Button("Скопировать описание") { UIPasteboard.general.string = prompt }
                        }
                        ShareLink(item:appState.mediaURL(item))
                        Button("Удалить",role:.destructive) { pendingDelete = item }
                    } label: { Image(systemName:"ellipsis.circle") }
                }
                if let prompt = item.prompt {
                    DisclosureGroup("Описание") { Text(prompt).font(.footnote).textSelection(.enabled) }.font(.caption)
                }
            }
        }.padding(14).oledCard(cornerRadius:14).disabled(appState.isGeneratingMedia)
    }
}
private struct StudioPreview: View {
    let url:URL
    let video:Bool
    let side:CGFloat
    @State private var preview:UIImage?
    var body: some View {
        Group {
            if let preview { Image(uiImage:preview).resizable().scaledToFill() }
            else { Image(systemName:video ? "film" : "photo") }
        }.frame(width:side,height:side).clipShape(RoundedRectangle(cornerRadius:10))
            .task(id:url) {
                guard !video else { return }
                let file = url
                let thumbnail = await Task.detached(priority:.utility) { () -> UIImage? in
                    let options: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                                                  kCGImageSourceThumbnailMaxPixelSize:204,
                                                  kCGImageSourceCreateThumbnailWithTransform:true]
                    guard let source = CGImageSourceCreateWithURL(file as CFURL,nil),
                          let cg = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else { return nil }
                    return UIImage(cgImage:cg)
                }.value
                if !Task.isCancelled { preview = thumbnail }
            }
    }
}
