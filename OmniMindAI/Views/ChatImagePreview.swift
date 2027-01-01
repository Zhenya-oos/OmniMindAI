import SwiftUI
import UIKit
import Photos
import ImageIO

struct ChatHistoryPhoto: View {
    let file: ChatAttachment
    let showsActions: Bool
    @State private var bytes: Data?
    @State private var preview: UIImage?
    @State private var missing = false
    var body: some View {
        Group {
            if let bytes, let preview {
                ChatImagePreview(data:bytes,image:preview,fileName:file.fileName,showsActions:showsActions)
            } else if missing { Label("Фото недоступно",systemImage:"photo") }
            else { ProgressView().frame(height:100) }
        }.task(id:file) {
            missing = false
            let source = file
            let result = await Task.detached(priority:.utility) { () -> (Data,UIImage)? in
                guard let data = source.binaryBytes, let ref = CGImageSourceCreateWithData(data as CFData,nil) else { return nil }
                let options: [CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                    kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:900]
                guard let image = CGImageSourceCreateThumbnailAtIndex(ref,0,options as CFDictionary) else { return nil }
                return (data,UIImage(cgImage:image))
            }.value
            guard !Task.isCancelled else { return }
            bytes = result?.0
            preview = result?.1
            missing = result == nil
        }
    }
}


struct ChatImagePreview: View {
    let data: Data
    let image: UIImage
    let fileName: String
    var showsActions = true
    @State private var fullscreen = false
    @State private var status: String?
    @State private var isSaving = false
    @State private var shareURL: URL?
    var body: some View {
        Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
            .onTapGesture { fullscreen = true }
            .accessibilityLabel("Изображение. Открыть на весь экран")
            .overlay(alignment: .topTrailing) {
                if showsActions { actions.padding(8) }
            }
            .contextMenu {
                Button { fullscreen = true } label: { Label("На весь экран", systemImage: "arrow.up.left.and.arrow.down.right") }
                Button { Task { await save() } } label: { Label("Сохранить в Фото", systemImage: "square.and.arrow.down") }
                Button { share() } label: { Label("Поделиться", systemImage: "square.and.arrow.up") }
                Button { UIPasteboard.general.image = UIImage(data:data) ?? image } label: { Label("Копировать", systemImage: "doc.on.doc") }
            }
            .fullScreenCover(isPresented: $fullscreen) {
                ZStack(alignment: .top) {
                    Color.black.ignoresSafeArea()
                    ZoomablePhoto(image: UIImage(data:data) ?? image).ignoresSafeArea(edges: .bottom)
                    HStack {
                        Button { fullscreen = false } label: { actionIcon("xmark") }.accessibilityLabel("Закрыть")
                        Spacer()
                        actions
                    }.padding(16)
                }.preferredColorScheme(.dark)
                .alert("Изображение", isPresented: statusBinding) { Button("ОК") { status = nil } } message: { Text(status ?? "") }
            }
            .alert("Изображение", isPresented: Binding(get: { !fullscreen && status != nil }, set: { if !$0 && !fullscreen { status = nil } })) {
                Button("ОК") { status = nil }
            } message: { Text(status ?? "") }
    }
    private var statusBinding: Binding<Bool> { Binding(get: { status != nil }, set: { if !$0 { status = nil } }) }
    private var actions: some View {
        HStack(spacing: 5) {
            Button { Task { await save() } } label: { actionIcon("square.and.arrow.down") }
                .disabled(isSaving).accessibilityLabel("Сохранить в Фото")
            Button { share() } label: { actionIcon("square.and.arrow.up") }.accessibilityLabel("Поделиться")
            Menu {
                Button { UIPasteboard.general.image = UIImage(data:data) ?? image } label: { Label("Копировать", systemImage: "doc.on.doc") }
                Button { fullscreen = true } label: { Label("На весь экран", systemImage: "arrow.up.left.and.arrow.down.right") }
            } label: { actionIcon("ellipsis") }.accessibilityLabel("Дополнительные действия")
        }.padding(3).background(.ultraThinMaterial, in: Capsule())
    }
    private func actionIcon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 36, height: 36).background(Color.black.opacity(0.36), in: Circle())
    }
    @MainActor private func save() async {
        guard !isSaving else { return }; isSaving = true; defer { isSaving = false }
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard access == .authorized || access == .limited else { status = "Разрешите добавление в Фото в настройках iOS."; return }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            }
            status = "Изображение сохранено в Фото."
        } catch { status = "Не удалось сохранить: " + error.localizedDescription }
    }
    @MainActor private func share() {
        do {
            let url: URL
            if let existing = shareURL, FileManager.default.fileExists(atPath: existing.path) { url = existing }
            else {
                let ext = ["png", "jpg", "jpeg", "webp"].contains((fileName as NSString).pathExtension.lowercased()) ? (fileName as NSString).pathExtension.lowercased() : "png"
                url = FileManager.default.temporaryDirectory.appendingPathComponent("Omni-" + UUID().uuidString).appendingPathExtension(ext)
                try data.write(to: url, options: .atomic); shareURL = url
            }
            NativeShareSheet.present(url: url, delaySeconds: 0.05)
        } catch { status = "Не удалось подготовить файл для отправки." }
    }
}

/// UIScrollView supplies native pinch zoom, panning and double-tap zoom.
private struct ZoomablePhoto: UIViewRepresentable {
    let image: UIImage
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.backgroundColor = .black
        scroll.minimumZoomScale = 1; scroll.maximumZoomScale = 5
        scroll.delegate = context.coordinator
        scroll.showsVerticalScrollIndicator = false; scroll.showsHorizontalScrollIndicator = false
        let view = UIImageView(image: image); view.contentMode = .scaleAspectFit
        view.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            view.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            view.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            view.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            view.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        ])
        context.coordinator.imageView = view
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        tap.numberOfTapsRequired = 2; scroll.addGestureRecognizer(tap)
        return scroll
    }
    func updateUIView(_ uiView: UIScrollView, context: Context) { context.coordinator.imageView?.image = image }
    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
        @objc func doubleTap(_ tap: UITapGestureRecognizer) {
            guard let scroll = tap.view as? UIScrollView else { return }
            if scroll.zoomScale > 1 { scroll.setZoomScale(1, animated: true) }
            else if let imageView {
                let p = tap.location(in: imageView), w = scroll.bounds.width / 2.5, h = scroll.bounds.height / 2.5
                scroll.zoom(to: CGRect(x: p.x - w/2, y: p.y - h/2, width: w, height: h), animated: true)
            }
        }
    }
}
