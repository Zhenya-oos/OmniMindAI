import SwiftUI
import AVKit

struct MediaStudioView: View {
    @EnvironmentObject var appState: AppViewModel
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
                    
                    // Текущая выбранная модель из Настроек
                    HStack {
                        Image(systemName: "cpu")
                            .foregroundColor(.blue)
                        Text(selectedTab == 0 ? "Модель: \(appState.selectedImageModel)" : "Модель: \(appState.selectedVideoModel)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(10)
                    
                    // Выбор соотношения сторон
                    HStack {
                        Text("Формат кадра:")
                            .font(.subheadline)
                        Spacer()
                        Picker("Формат", selection: $appState.studioAspectRatio) {
                            ForEach(aspectRatios, id: \.self) { ratio in
                                Text(ratio).tag(ratio)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(10)
                    
                    // Поле ввода промпта
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Описание сцены (Промпт)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        TextField("Опиши детально, что нужно сгенерировать...", text: $appState.studioPrompt, axis: .vertical)
                            .lineLimit(3...6)
                            .padding(12)
                            .background(Color(.secondarySystemBackground))
                            .cornerRadius(12)
                            .focused($isPromptFocused)
                    }
                    
                    // Кнопка запуска генерации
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
                        HStack {
                            if appState.isGeneratingMedia {
                                ProgressView()
                                    .tint(.white)
                                    .padding(.trailing, 6)
                                Text(selectedTab == 0 ? "Рисуем изображение..." : "Рендерим видео (до 2 мин)...")
                            } else {
                                Image(systemName: selectedTab == 0 ? "wand.and.stars" : "film")
                                Text(selectedTab == 0 ? "Сгенерировать фото" : "Сгенерировать видео")
                            }
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(canGenerate ? Color.blue : Color.gray)
                        .foregroundColor(.white)
                        .cornerRadius(14)
                    }
                    .disabled(!canGenerate || appState.isGeneratingMedia)
                    
                    // Вывод ошибки, если API вернул отказ
                    if let error = appState.studioError {
                        Text("⚠️ \(error)")
                            .font(.caption)
                            .foregroundColor(.red)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.1))
                            .cornerRadius(12)
                    }
                    
                    // Результат: Сгенерированное изображение
                    if let image = appState.generatedImage {
                        VStack(spacing: 12) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .cornerRadius(16)
                                .shadow(radius: 4)
                            
                            HStack(spacing: 12) {
                                Button {
                                    UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                                    savedAlertMessage = "Изображение сохранено в Фотоплёнку!"
                                } label: {
                                    Label("В Галерею", systemImage: "square.and.arrow.down")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                
                                ShareLink(item: Image(uiImage: image), preview: SharePreview("OmniMind AI Art", image: Image(uiImage: image))) {
                                    Label("Поделиться", systemImage: "square.and.arrow.up")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                    
                    // Результат: Сгенерированное видео
                    if let videoURL = appState.generatedVideoURL {
                        VStack(spacing: 12) {
                            VideoPlayer(player: AVPlayer(url: videoURL))
                                .frame(height: 260)
                                .cornerRadius(16)
                            
                            ShareLink(item: videoURL) {
                                Label("Сохранить или отправить видео", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .onTapGesture {
                isPromptFocused = false
            }
            .navigationTitle("Медиа-студия")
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
