import SwiftUI

@main
struct OmniMindAIApp: App {
    @StateObject private var appState = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .onOpenURL { url in Task { await appState.handleCloudCallback(url) } }
        }
    }
}
