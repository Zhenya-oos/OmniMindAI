import SwiftUI
import VisionKit
import Vision
import UIKit

// MARK: - Нативный сканер документов + OCR (Vision: RU / EN)
struct DocumentTextScannerView: UIViewControllerRepresentable {
    let onRecognized: (String) -> Void
    let onError: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    
    static var isSupported: Bool {
        VNDocumentCameraViewController.isSupported
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }
    
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }
    
    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}
    
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentTextScannerView
        
        init(parent: DocumentTextScannerView) {
            self.parent = parent
        }
        
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            parent.dismiss()
        }
        
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            let message = error.localizedDescription
            parent.dismiss()
            parent.onError("Ошибка сканера: \(message)")
        }
        
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let cgImages: [CGImage] = (0..<scan.pageCount).compactMap { index in
                scan.imageOfPage(at: index).cgImage
            }
            parent.dismiss()
            
            guard !cgImages.isEmpty else {
                parent.onError("Не удалось получить изображение со сканера.")
                return
            }
            
            Task.detached(priority: .userInitiated) { [onRecognized = parent.onRecognized, onError = parent.onError] in
                do {
                    let recognizedText = try Self.recognizeText(from: cgImages)
                    await MainActor.run {
                        if recognizedText.isEmpty {
                            onError("На отсканированной странице не удалось распознать текст.")
                        } else {
                            onRecognized(recognizedText)
                        }
                    }
                } catch {
                    await MainActor.run {
                        onError("Ошибка распознавания текста: \(error.localizedDescription)")
                    }
                }
            }
        }
        
        private static func recognizeText(from images: [CGImage]) throws -> String {
            var pageTexts: [String] = []
            
            for cgImage in images {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["ru-RU", "en-US"]
                request.usesLanguageCorrection = true
                
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                try handler.perform([request])
                
                let observations = request.results ?? []
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                let pageBody = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if !pageBody.isEmpty {
                    pageTexts.append(pageBody)
                }
            }
            
            return pageTexts.joined(separator: "\n\n")
        }
    }
}

// MARK: - Нативная камера iPhone для фото-вложений в чат
struct CameraCaptureView: UIViewControllerRepresentable {
    let onImageCaptured: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    
    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }
    
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }
    
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraCaptureView
        
        init(parent: CameraCaptureView) {
            self.parent = parent
        }
        
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
        
        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage,
               let jpegData = image.jpegData(compressionQuality: 0.85) {
                parent.onImageCaptured(jpegData)
            }
            parent.dismiss()
        }
    }
}
