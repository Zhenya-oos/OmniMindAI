import SwiftUI
import AVKit

struct MediaStudioView: View {
    @EnvironmentObject var appState: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isPromptFocused: Bool
    @State private var selectedTab: Int = 0 // 0 = Изображение, 1 = Видео
    @State private var savedAlertMessage: String?
    
    private let aspectRatios = ["1:1", "16:9", "9:16", "4:3", "3:4"]
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Переключатель Фото / Видео
                    Picker("Тип медиа", selection: $selectedTab) {
                        Text("🖼 Изображение").tag(0)
                        Text("🎬 Видео (Veo)").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: selectedTab) { _, _ in
                        HapticSoundService.shared.select()
                    }
                    
                    // Активная модель из Настроек
                    HStack(spacing: 10) {
                        Image(systemName: "cpu")
                            .foregroundStyle(OmniTheme.neonHorizontalGradient)
                        Text(selectedTab == 0 ? "Модель: \(AnyModelCatalog.title(appState.selectedImageModel) ?? appState.selectedImageModel)" : "Модель: \(appState.selectedVideoModel)")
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
                            ForEach(appState.availableImageModels, id: \.self) { Text(AnyModelCatalog.title($0) ?? ModelBrandFormatter.format($0).shortModelName).tag($0) }
                        }.tint(OmniTheme.neonCyan).onChange(of: appState.selectedImageModel) { _, _ in appState.saveSettings() }.disabled(appState.isGeneratingMedia)
                    }
                    // Выбор соотношения сторон
                    HStack {
                        Text("Формат кадра:")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.9))
                        Spacer()
                        if selectedTab == 0 && appState.selectedImageModel == AnyModelCatalog.flux {
                            Text("1:1 • 1024 × 1024").font(.caption).foregroundStyle(.secondary)
                        } else {
                        Picker("Формат", selection: $appState.studioAspectRatio) {
                            ForEach(aspectRatios, id: \.self) { ratio in
                                Text(ratio).tag(ratio)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(OmniTheme.neonCyan)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .oledCard(cornerRadius: 14)
                    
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
                        Task {
                            if selectedTab == 0 {
                                await appState.createImageInStudio()
                            } else {
                                await appState.createVideoInStudio()
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if appState.isGeneratingMedia {
                                ProgressView()
                                    .tint(.white)
                                Text(selectedTab == 0 ? "Рисуем изображение..." : "Рендерим видео (до 2 мин)...")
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
                                    HapticSoundService.shared.success()
                                    UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                                    savedAlertMessage = "Изображение сохранено в Фотоплёнку!"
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
                            VideoPlayer(player: AVPlayer(url: videoURL))
                                .frame(height: 260)
                                .cornerRadius(18)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 18)
                                        .stroke(OmniTheme.subtleBorder, lineWidth: 1)
                                )
                            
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
    
    private var canGenerate: Bool {
        !appState.studioPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
