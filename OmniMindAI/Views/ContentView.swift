import SwiftUI

struct ContentView: View {
    @EnvironmentObject var appState: AppViewModel
    @State private var showLaunchSplash: Bool = true
    
    var body: some View {
        ZStack {
            ChatView()
            
            if showLaunchSplash {
                OmniMindSplashView {
                    withAnimation(.easeOut(duration: 0.2)) {
                        showLaunchSplash = false
                    }
                }
                .zIndex(100)
            }
        }
        .background(OmniTheme.oledBlack.ignoresSafeArea())
        .tint(OmniTheme.neonCyan)
        .preferredColorScheme(.dark)
        .environment(\.locale, appState.appLanguage.locale)
    }
}
