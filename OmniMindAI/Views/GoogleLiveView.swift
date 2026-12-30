import SwiftUI

/// Engine choice is local preferences only. Classic remains the original full UI.
@MainActor
struct LiveEngineSelectorView: View {
    let activeModelTitle: String
    let localeIdentifier: String
    let apiKey: String
    let identity: String
    let chatContext: String
    @AppStorage("omni_live_voice_34") private var voice = "Default"
    @AppStorage("omni_live_context_34") private var shareContext = false
    @AppStorage("omni_live_interrupt_35") private var allowInterruption = true
    let onSendTranscript: (String) async -> String?
    let onSaveGoogleTurn: (String, String, String) -> Void
    let onClose: () -> Void
    @AppStorage("omni_live_engine_33") private var selection = LiveEngineChoice.gemini4
    @AppStorage("omni_live_translate_target") private var target = "en"
    @State private var showClassic = false
    @State private var muted = false
    @StateObject private var live = GoogleLiveService()
    @Environment(\.scenePhase) private var scenePhase
    private let languages = [("ru","Русский"),("en","English"),("de","Deutsch"),("fr","Français"),("es","Español"),("it","Italiano"),("sv","Svenska"),("ja","日本語"),("zh","中文"),("ko","한국어"),("pt","Português"),("ar","العربية"),("uk","Українська"),("hi","हिन्दी"),("tr","Türkçe")]
    var body: some View {
        ZStack {
            OmniTheme.oledBlack.ignoresSafeArea()
            VStack(spacing: 18) {
                HStack {
                    Text("Live").font(.title2.bold()).foregroundStyle(OmniTheme.neonHorizontalGradient)
                    Spacer()
                    Button { live.stop(); onClose() } label: { Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white.opacity(0.8)) }
                }
                Picker("Голосовой движок", selection: $selection) {
                    ForEach(LiveEngineChoice.allCases) { Text($0.title).tag($0) }
                }.pickerStyle(.menu).tint(OmniTheme.neonCyan).disabled(live.isConnected || live.isConnecting)
                if selection != .classic && !selection.isTranslation {
                    Picker("Голос", selection: $voice) { ForEach(GoogleLiveProtocol.voices, id: \.self) { Text($0).tag($0) } }.tint(OmniTheme.neonCyan).disabled(live.isConnected || live.isConnecting)
                    Button("Прослушать голос (Google)") {
                        live.onTurn = nil
                        Task { await live.start(engine: selection, key: apiKey, targetLanguage: target, voice: voice, preview: true) }
                    }.disabled(live.isConnected || live.isConnecting)
                    Toggle("Контекст чата и память", isOn: $shareContext).disabled(live.isConnected || live.isConnecting)
                    Toggle("Разрешить перебивать голос", isOn: $allowInterruption).disabled(live.isConnected || live.isConnecting)
                    Text("Микрофон остаётся активным во время ответа. Эхо подавляет голосовой аудиотракт iOS.").font(.caption2).foregroundStyle(.secondary)
                }
                if selection.isTranslation {
                    Picker("Язык перевода", selection: $target) {
                        ForEach(languages.map { $0.0 }, id: \.self) { code in Text(languages.first { $0.0 == code }?.1 ?? code).tag(code) }
                    }.tint(OmniTheme.neonCyan).disabled(live.isConnected || live.isConnecting)
                }
                Spacer(minLength: 4)
                OmniMindNeonLogoView(size: 140, audioLevel: live.isPlaying ? 0.7 : live.isMicActive ? 0.25 : 0)
                Text(live.status).font(.headline).foregroundStyle(OmniTheme.neonHorizontalGradient)
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if live.isConnected, let time = live.connectionTime {
                            Text(String(format:"Соединение · %.2f с", time)).font(.caption).monospacedDigit()
                        }
                        if let error = live.error { Text(error).foregroundStyle(.red).font(.footnote) }
                        if !live.inputText.isEmpty { Text(live.inputText).foregroundStyle(.white.opacity(0.75)) }
                        if !live.outputText.isEmpty { Text(live.outputText).foregroundStyle(.white) }
                        if !live.isConnected && !live.isConnecting {
                            Text(selection == .classic ? "Исходный голосовой режим использует выбранную в чате модель." : "Звук микрофона будет передаваться напрямую Google с вашим API-ключом. При включении контекста Google также получит часть текущего чата и профиль. Поиск не передаётся. Предпрослушивание расходует квоту. Квоты зависят от вашего аккаунта.")
                                .font(.footnote).foregroundStyle(.white.opacity(0.6))
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }.frame(maxHeight: 230)
                Spacer(minLength: 4)
                if live.isConnected {
                    HStack(spacing: 26) {
                        GlassCircleButton(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill", isHighlighted: !muted) { muted.toggle(); live.setMuted(muted) }
                        GlassCircleButton(systemName: live.isMicActive ? "mic.fill" : "mic.slash.fill", isHighlighted: live.isMicActive) { Task { await live.toggleMicrophone() } }
                        GlassCircleButton(systemName: "stop.fill") { live.stop() }
                    }
                } else {
                    Button {
                        if selection == .classic { showClassic = true }
                        else if live.isConnecting { live.stop() }
                        else {
                            muted = false; live.setMuted(false)
                            let engine = selection
                            live.onTurn = { input, output in if !engine.isTranslation { onSaveGoogleTurn(input, output, engine.rawValue) } }
                            Task { await live.start(engine: engine, key: apiKey, targetLanguage: target, voice: voice, context: engine.isTranslation ? "" : identity + "\n" + (shareContext ? chatContext : ""), allowInterruption: allowInterruption) }
                        }
                    } label: {
                        Label(live.isConnecting ? "Отменить" : (live.error == nil ? "Начать" : "Подключиться снова"), systemImage: live.isConnecting ? "stop.fill" : "mic.fill")
                            .font(.headline).padding(18).frame(maxWidth: .infinity).background(OmniTheme.neonGradient, in: Capsule()).foregroundStyle(.white)
                    }
                }
            }.padding(24)
        }
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $showClassic) {
            LiveVoiceOverlayView(activeModelTitle: activeModelTitle, localeIdentifier: localeIdentifier, onSendTranscript: onSendTranscript, onClose: { showClassic = false })
        }
        .onChange(of: selection) { _, _ in live.stop() }
        .onChange(of: scenePhase) { _, phase in if phase == .background { live.stop() } }
        .onDisappear { live.stop() }
    }
}
