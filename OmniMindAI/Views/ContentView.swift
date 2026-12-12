import SwiftUI

struct ContentView: View {
    @EnvironmentObject var appState: AppViewModel

    var body: some View {
        TabView {
            ChatView()
                .tabItem {
                    Label("Чат", systemImage: "bubble.left.and.bubble.right.fill")
                }

            MediaStudioView()
                .tabItem {
                    Label("Студия", systemImage: "wand.and.stars")
                }

            LocalModelsView()
                .tabItem {
                    Label("Модели", systemImage: "cpu.fill")
                }

            SettingsView()
                .tabItem {
                    Label("Настройки", systemImage: "key.fill")
                }
        }
        .tint(.indigo)
    }
}
