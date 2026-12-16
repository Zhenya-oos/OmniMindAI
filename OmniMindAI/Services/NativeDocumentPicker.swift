import Foundation
import UIKit
import UniformTypeIdentifiers

@MainActor
final class NativeDocumentPicker: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    private static var activePicker: NativeDocumentPicker?
    
    private let onPick: ([URL]) -> Void
    private let onCancel: (() -> Void)?
    
    private init(onPick: @escaping ([URL]) -> Void, onCancel: (() -> Void)?) {
        self.onPick = onPick
        self.onCancel = onCancel
    }
    
    /// Нативный показ UIDocumentPickerViewController поверх текущего верхнего ViewController.
    /// Используй delaySeconds (например 0.25) при вызове из SwiftUI Menu, чтобы меню успело закрыться.
    static func present(
        contentTypes: [UTType],
        asCopy: Bool,
        allowsMultipleSelection: Bool = false,
        delaySeconds: Double = 0.0,
        onPick: @escaping ([URL]) -> Void,
        onCancel: (() -> Void)? = nil
    ) {
        let launch = {
            guard let presenter = topMostViewController() else {
                onCancel?()
                return
            }
            
            let coordinator = NativeDocumentPicker(onPick: onPick, onCancel: onCancel)
            activePicker = coordinator
            
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: contentTypes, asCopy: asCopy)
            picker.delegate = coordinator
            picker.allowsMultipleSelection = allowsMultipleSelection
            picker.shouldShowFileExtensions = true
            picker.presentationController?.delegate = coordinator
            
            presenter.present(picker, animated: true)
        }
        
        if delaySeconds > 0 {
            Task { @MainActor in
                let nanos = UInt64(delaySeconds * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
                launch()
            }
        } else {
            launch()
        }
    }
    
    private static func topMostViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let keyWindow = activeScene?.windows.first(where: { $0.isKeyWindow }) ?? activeScene?.windows.first
        
        guard var current = keyWindow?.rootViewController else { return nil }
        while let presented = current.presentedViewController, !presented.isBeingDismissed {
            current = presented
        }
        return current
    }
    
    // MARK: - UIDocumentPickerDelegate
    nonisolated func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        Task { @MainActor in
            let callback = self.onPick
            Self.activePicker = nil
            callback(urls)
        }
    }
    
    nonisolated func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Task { @MainActor in
            let callback = self.onCancel
            Self.activePicker = nil
            callback?()
        }
    }
    
    // MARK: - UIAdaptivePresentationControllerDelegate (свайп вниз)
    nonisolated func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        Task { @MainActor in
            let callback = self.onCancel
            Self.activePicker = nil
            callback?()
        }
    }
}
