import SwiftUI
import UIKit
import Combine

@main
struct OmniMindAIApp: App {
    @StateObject private var appState = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .onReceive(NotificationCenter.default.publisher(for:UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    LocalLLMService.shared.memoryWarning()
                }
                .onOpenURL { url in Task { await appState.handleCloudCallback(url) } }
        }
    }
}
