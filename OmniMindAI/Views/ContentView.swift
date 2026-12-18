import SwiftUI

struct ContentView: View {
    @EnvironmentObject var appState: AppViewModel
    
    var body: some View {
        ChatView()
            .background(OmniTheme.oledBlack.ignoresSafeArea())
            .tint(OmniTheme.neonCyan)
            .preferredColorScheme(.dark)
            .environment(\.locale, appState.appLanguage.locale)
    }
}
