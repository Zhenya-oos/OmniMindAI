import SwiftUI
import AVKit

struct MediaStudioView: View {
    @EnvironmentObject var appState: AppViewModel
    @State private var mediaType: Int = 0
    @State private var prompt: String = ""
    @State private var aspectRatio: String = "1:1"
    @State private var isWorking: Bool = false
    @State private var statusText: String = ""
    @State private var generatedImage: UIImage? = nil
    @State private var generatedVideoURL: URL? = nil
    @State private var errorMessage: String? = nil

    let ratios = ["1:1", "16:9", "9:16", "4:3"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Тип генерации", selection: $mediaType) {
                        Text("Изображение (Imagen 3)").tag(0)
                        Text("Видео (Veo 2)").tag(1)
                    }
                    .pickerStyle(.segmented)

                    TextField("Опиши сцену детально (на английском или русском)...", text: $prompt, axis: .vertical)
                        .lineLimit(3...6)
                        .padding(12)
                        .background(Color(.secondarySystemBackground))
                        .cornerRadius(12)

                    if mediaType == 0 {
                        HStack {
                            Text("Формат:")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            Spacer()
                            Picker("Формат", selection: $aspectRatio) {
                                ForEach(ratios, id: \.self) { r in
                                    Text(r).tag(r)
                                }
                            }
                            .pickerStyle(.menu)
                        }
                        .padding(.horizontal, 4)
                    }

                    Button {
                        Task { await runGeneration() }
                    } label: {
                        HStack {
                            if isWorking {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: mediaType == 0 ? "photo.artframe" : "video.fill")
                            }
                            Text(isWorking ? "Генерация..." : (mediaType == 0 ? "Создать изображение" : "Создать видео"))
                                .bold()
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(prompt.isEmpty || isWorking ? Color.gray : Color.indigo)
                        .foregroundColor(.white)
                        .cornerRadius(14)
                    }
                    .disabled(prompt.isEmpty || isWorking)

                    if !statusText.isEmpty {
                        Text(statusText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    if let err = errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundColor(.red)
                            .padding()
                            .background(Color.red.opacity(0.1))
                            .cornerRadius(10)
                    }

                    if let img = generatedImage, mediaType == 0 {
                        VStack(spacing: 12) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .cornerRadius(16)

                            Button {
                                UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
                                statusText = "Сохранено в Фото!"
                            } label: {
                                Label("Сохранить в галерею", systemImage: "square.and.arrow.down")
                                    .frame(maxWidth: .infinity)
                                    .padding(12)
                                    .background(Color(.secondarySystemBackground))
                                    .cornerRadius(12)
                            }
                        }
                    }

                    if let vidURL = generatedVideoURL, mediaType == 1 {
                        VStack(spacing: 12) {
                            VideoPlayer(player: AVPlayer(url: vidURL))
                                .frame(height: 240)
                                .cornerRadius(16)

                            ShareLink(item: vidURL) {
                                Label("Экспортировать / Сохранить MP4", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                                    .padding(12)
                                    .background(Color(.secondarySystemBackground))
                                    .cornerRadius(12)
                            }
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Медиа-студия")
        }
    }

    private func runGeneration() async {
        isWorking = true
        errorMessage = nil
        statusText = ""

        do {
            if mediaType == 0 {
                statusText = "Генерация изображения через Imagen 3..."
                let img = try await GeminiService.shared.generateImage(
                    prompt: prompt,
                    aspectRatio: aspectRatio,
                    apiKey: appState.geminiAPIKey
                )
                generatedImage = img
                statusText = "Готово!"
            } else {
                let url = try await GeminiService.shared.generateVideo(
                    prompt: prompt,
                    apiKey: appState.geminiAPIKey
                ) { st in
                    statusText = st
                }
                generatedVideoURL = url
                statusText = "Видео готово!"
            }
        } catch {
            errorMessage = error.localizedDescription
            statusText = ""
        }

        isWorking = false
    }
}
