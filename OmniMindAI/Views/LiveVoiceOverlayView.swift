import SwiftUI

// MARK: - Живая неоновая голосовая волна (для кнопки в капсуле и Live-экрана)
struct VoiceWaveformView: View {
    let levels: [CGFloat]
    var isActive: Bool
    var barWidth: CGFloat = 3
    var maxHeight: CGFloat = 18
    var spacing: CGFloat = 2.5
    
    var body: some View {
        HStack(alignment: .center, spacing: spacing) {
            ForEach(Array(levels.enumerated()), id: \.offset) { idx, level in
                let idleHeight: CGFloat = {
                    let center = Double(levels.count - 1) / 2.0
                    let dist = abs(Double(idx) - center) / max(center, 1.0)
                    return max(4, maxHeight * CGFloat(0.62 - dist * 0.36))
                }()
                let activeHeight = max(4, maxHeight * min(max(level, 0.16), 1.0))
                
                Capsule()
                    .fill(isActive ? AnyShapeStyle(OmniTheme.neonGradient) : AnyShapeStyle(Color.white.opacity(0.82)))
                    .frame(width: barWidth, height: isActive ? activeHeight : idleHeight)
                    .animation(.easeOut(duration: 0.10), value: level)
            }
        }
        .frame(height: maxHeight)
    }
}

// MARK: - Полноэкранный OLED Live-режим общения голосом
struct LiveVoiceOverlayView: View {
    let activeModelTitle: String
    let localeIdentifier: String
    let onSendTranscript: (String) async -> String?
    let onClose: () -> Void
    
    @ObservedObject private var voice = VoiceLiveService.shared
    @State private var isVoiceOutputEnabled: Bool = true
    @State private var lastAssistantReply: String = ""
    @State private var isProcessingTurn: Bool = false
    @State private var isVisible = false
    
    var body: some View {
        ZStack {
            OmniTheme.oledBlack.ignoresSafeArea()
            
            // Мягкое фоновое неоновое свечение
            RadialGradient(
                colors: [
                    glowColor.opacity(0.18 + Double(voice.audioLevel) * 0.14),
                    Color.clear
                ],
                center: .center,
                startRadius: 20,
                endRadius: 340
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.25), value: voice.phase)
            
            VStack(spacing: 20) {
                // Верхняя панель Live-режима
                HStack {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(statusDotColor)
                            .frame(width: 8, height: 8)
                        Text(activeModelTitle)
                            .font(OmniTheme.roundedDisplay(13, weight: .semibold))
                            .foregroundColor(.white.opacity(0.92))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(OmniTheme.subtleBorder, lineWidth: 1))
                    
                    Spacer()
                    
                    GlassCircleButton(
                        systemName: isVoiceOutputEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                        isHighlighted: isVoiceOutputEnabled
                    ) {
                        isVoiceOutputEnabled.toggle()
                        if !isVoiceOutputEnabled {
                            voice.stopSpeaking()
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                
                Spacer()
                
                // Центральное ядро OmniMind с Metal-шейдером
                VStack(spacing: 18) {
                    OmniMindNeonLogoView(
                        size: 148,
                        audioLevel: voice.phase == .thinking ? 0.35 : voice.audioLevel
                    )
                    
                    VoiceWaveformView(
                        levels: voice.barLevels,
                        isActive: voice.isRecording || voice.isSpeaking,
                        barWidth: 4,
                        maxHeight: 28,
                        spacing: 5
                    )
                    
                    Text(statusTitle)
                        .font(OmniTheme.roundedDisplay(18, weight: .semibold))
                        .foregroundStyle(OmniTheme.neonHorizontalGradient)
                }
                
                // Живой текст распознавания или фрагмент ответа ИИ
                ScrollView {
                    VStack(spacing: 10) {
                        if let err = voice.errorMessage {
                            Text(err)
                                .font(.footnote)
                                .foregroundColor(.red.opacity(0.9))
                                .multilineTextAlignment(.center)
                                .padding(12)
                                .oledCard(cornerRadius: 14)
                        } else if !voice.recognizedText.isEmpty {
                            Text(voice.recognizedText)
                                .font(.body)
                                .foregroundColor(.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 12)
                        } else if !lastAssistantReply.isEmpty {
                            Text(lastAssistantReply)
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.78))
                                .multilineTextAlignment(.center)
                                .lineLimit(6)
                                .padding(.horizontal, 12)
                        } else {
                            Text("Говорите свободно — после короткой паузы OmniMind автоматически ответит.")
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.5))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                        }
                    }
                }
                .frame(maxHeight: 150)
                .padding(.horizontal, 20)
                
                Spacer()
                
                // Нижние кнопки управления Live-сессией
                HStack(spacing: 32) {
                    // Сбросить / повторить прослушивание
                    GlassCircleButton(systemName: "arrow.clockwise", size: 54, iconSize: 20) {
                        Task {
                            await restartListening()
                        }
                    }
                    .disabled(isProcessingTurn)
                    
                    // Главная кнопка микрофона / отправки / прерывания
                    Button {
                        handlePrimaryTap()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(OmniTheme.neonGradient)
                                .frame(width: 76, height: 76)
                                .shadow(color: OmniTheme.neonCyan.opacity(0.45), radius: 16)
                            
                            if isProcessingTurn {
                                ProgressView()
                                    .tint(.white)
                                    .scaleEffect(1.2)
                            } else {
                                Image(systemName: primaryButtonIcon)
                                    .font(.system(size: 26, weight: .bold))
                                    .foregroundColor(.white)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isProcessingTurn)
                    
                    // Закрыть Live-режим
                    Button {
                        HapticSoundService.shared.liveStop()
                        voice.cancelAll()
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 54, height: 54)
                            .background(Color.red.opacity(0.24), in: Circle())
                            .overlay(Circle().stroke(Color.red.opacity(0.45), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.bottom, 34)
            }
        }
        .preferredColorScheme(.dark)
        .task {
            isVisible = true
            await restartListening()
        }
        .onDisappear {
            isVisible = false
            voice.cancelAll()
        }
    }
    
    private var glowColor: Color {
        switch voice.phase {
        case .listening: return OmniTheme.neonCyan
        case .thinking: return OmniTheme.neonIndigo
        case .speaking: return OmniTheme.neonViolet
        case .idle: return OmniTheme.neonIndigo
        }
    }
    
    private var statusDotColor: Color {
        switch voice.phase {
        case .listening: return .green
        case .thinking: return OmniTheme.neonCyan
        case .speaking: return OmniTheme.neonViolet
        case .idle: return .gray
        }
    }
    
    private var statusTitle: String {
        if isProcessingTurn || voice.phase == .thinking {
            return "OmniMind думает..."
        }
        switch voice.phase {
        case .listening: return "Слушаю..."
        case .speaking: return "Отвечаю голосом..."
        case .thinking: return "OmniMind думает..."
        case .idle: return "Нажмите, чтобы говорить"
        }
    }
    
    private var primaryButtonIcon: String {
        if voice.isRecording {
            return voice.recognizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "stop.fill"
                : "arrow.up"
        }
        if voice.isSpeaking {
            return "hand.raised.fill"
        }
        return "mic.fill"
    }
    
    private func handlePrimaryTap() {
        if voice.isRecording {
            let captured = voice.stopListening()
            if !captured.isEmpty {
                submitTurn(captured)
            }
        } else if voice.isSpeaking {
            voice.stopSpeaking()
            Task { await restartListening() }
        } else {
            Task { await restartListening() }
        }
    }
    
    private func restartListening() async {
        guard isVisible, !isProcessingTurn else { return }
        await voice.startListening(
            localeIdentifier: localeIdentifier,
            autoSubmitOnSilence: true
        ) { committedText in
            submitTurn(committedText)
        }
    }
    
    private func submitTurn(_ prompt: String) {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isProcessingTurn else { return }
        
        isProcessingTurn = true
        voice.phase = .thinking
        
        Task {
            let reply = await onSendTranscript(trimmed)
            isProcessingTurn = false
            guard isVisible else { return }
            
            guard let reply, !reply.isEmpty else {
                voice.phase = .idle
                return
            }
            
            lastAssistantReply = reply
            if isVoiceOutputEnabled {
                voice.speak(reply, localeIdentifier: localeIdentifier) {
                    Task { @MainActor in
                        await restartListening()
                    }
                }
            } else {
                await restartListening()
            }
        }
    }
}
