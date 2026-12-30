import SwiftUI
import UIKit
import Combine

@main
struct OmniMindAIApp: App {
    @UIApplicationDelegateAdaptor(OmniNotifications.self) private var notifications
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var appState = AppViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .preferredColorScheme(.dark)
                .task(id: "\(appState.agentEpoch)-\(scenePhase == .active)") {
                    if scenePhase == .active { await appState.runAgentLoop() }
                }
                .onReceive(NotificationCenter.default.publisher(for:UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    LocalLLMService.shared.memoryWarning()
                }
                .onOpenURL { url in Task { await appState.handleCloudCallback(url) } }
        }
    }
}
