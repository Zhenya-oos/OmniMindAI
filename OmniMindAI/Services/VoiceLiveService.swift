import Foundation
import SwiftUI
import Speech
import AVFoundation

enum VoiceLivePhase: Equatable {
    case idle
    case listening
    case thinking
    case speaking
}

@MainActor
final class VoiceLiveService: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = VoiceLiveService()
    
    @Published var phase: VoiceLivePhase = .idle
    @Published var isRecording: Bool = false
    @Published var isSpeaking: Bool = false
    @Published var recognizedText: String = ""
    @Published var audioLevel: CGFloat = 0.0
    @Published var barLevels: [CGFloat] = Array(repeating: 0.14, count: 9)
    @Published var errorMessage: String? = nil
    
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var speechRecognizer: SFSpeechRecognizer?
    private let synthesizer = AVSpeechSynthesizer()
    
    private var silenceTimerTask: Task<Void, Never>?
    private var speakingPulseTask: Task<Void, Never>?
    private var autoSubmitHandler: ((String) -> Void)?
    private var speechFinishedHandler: (() -> Void)?
    private var autoSubmitEnabled: Bool = false
    private var recognitionGeneration = UUID()
    private var hasInputTap = false
    private var lastLevelUpdate = Date.distantPast
    private var activeUtterance: AVSpeechUtterance?
    private var remainingSpeech = ArraySlice<String>()
    private var speechLanguage = "ru-RU"
    
    private override init() {
        super.init()
        synthesizer.delegate = self
    }
    
    // MARK: - Проверка разрешений (Микрофон + Распознавание речи)
    func requestPermissions() async -> Bool {
        let micGranted = await AVAudioApplication.requestRecordPermission()
        guard micGranted else {
            errorMessage = "Нет доступа к микрофону. Разрешите его в Настройках iPhone → OmniMind AI."
            return false
        }
        
        let speechStatus: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        guard speechStatus == .authorized else {
            errorMessage = "Нет доступа к распознаванию речи. Разрешите его в Настройках iPhone → OmniMind AI."
            return false
        }
        
        return true
    }
    
    // MARK: - Старт прослушивания микрофона
    func startListening(
        localeIdentifier: String,
        autoSubmitOnSilence: Bool = false,
        onSilenceCommit: ((String) -> Void)? = nil
    ) async {
        errorMessage = nil
        stopSpeaking()
        stopAudioEngineOnly()
        
        let generation = recognitionGeneration
        let granted = await requestPermissions()
        guard generation == recognitionGeneration, !Task.isCancelled else { return }
        guard granted else {
            HapticSoundService.shared.error()
            return
        }
        
        let locale = Locale(identifier: localeIdentifier)
        guard let recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(locale: Locale(identifier: "ru-RU")),
              recognizer.isAvailable else {
            errorMessage = "Распознавание речи временно недоступно на устройстве."
            HapticSoundService.shared.error()
            return
        }
        
        speechRecognizer = recognizer
        autoSubmitEnabled = autoSubmitOnSilence
        autoSubmitHandler = onSilenceCommit
        recognizedText = ""
        
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: [.defaultToSpeaker, .allowBluetooth, .duckOthers]
            )
            try session.setActive(true)
        } catch {
            errorMessage = "Не удалось активировать аудиосессию: \(error.localizedDescription)"
            HapticSoundService.shared.error()
            return
        }
        
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        recognitionRequest = request
        
        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        guard recordingFormat.sampleRate > 0, recordingFormat.channelCount > 0 else {
            errorMessage = "Микрофон недоступен: проверьте аудиоустройство."
            stopAudioEngineOnly()
            deactivateAudioSessionIfIdle()
            return
        }
        
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: recordingFormat) { [weak self] buffer, _ in
            request.append(buffer)
            let level = Self.computeNormalizedLevel(from: buffer)
            Task { @MainActor [weak self] in
                self?.updateLiveLevels(with: level)
            }
        }
        
        hasInputTap = true
        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            stopAudioEngineOnly()
            errorMessage = "Не удалось запустить запись: \(error.localizedDescription)"
            HapticSoundService.shared.error()
            return
        }
        
        isRecording = true
        phase = .listening
        HapticSoundService.shared.liveStart()
        
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let transcript = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let nsErr = error as NSError?
            
            Task { @MainActor [weak self] in
                guard let self, self.recognitionGeneration == generation, self.isRecording else { return }
                
                if let transcript, !transcript.isEmpty {
                    self.recognizedText = transcript
                    if self.autoSubmitEnabled && self.isRecording {
                        self.scheduleSilenceCommit()
                    }
                }
                
                if isFinal {
                    let finalText = self.recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if self.autoSubmitEnabled && !finalText.isEmpty && self.isRecording {
                        self.commitRecognizedSpeech()
                    } else if self.autoSubmitEnabled {
                        self.errorMessage = "Речь не распознана. Нажмите микрофон для повтора."
                        _ = self.stopListening()
                    }
                } else if let nsErr, self.isRecording {
                    self.errorMessage = nsErr.localizedDescription
                    _ = self.stopListening()
                }
            }
        }
    }
    
    // MARK: - Остановка прослушивания с возвратом текста
    @discardableResult
    func stopListening() -> String {
        let finalText = recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let wasRecording = isRecording
        
        silenceTimerTask?.cancel()
        silenceTimerTask = nil
        autoSubmitHandler = nil
        autoSubmitEnabled = false
        
        stopAudioEngineOnly()
        isRecording = false
        resetWaveLevels()
        
        if phase == .listening {
            phase = .idle
        }
        if wasRecording {
            HapticSoundService.shared.liveStop()
        }
        
        deactivateAudioSessionIfIdle()
        return finalText
    }
    
    // MARK: - Озвучка ответа ИИ (TTS с очисткой Markdown)
    func speak(_ rawText: String, localeIdentifier: String, onFinished: (() -> Void)? = nil) {
        stopAudioEngineOnly()
        isRecording = false
        silenceTimerTask?.cancel()
        silenceTimerTask = nil
        
        stopSpeaking()
        let spokenText = Self.cleanMarkdownForSpeech(rawText)
        guard !spokenText.isEmpty else {
            phase = .idle
            onFinished?()
            return
        }
        
        speechFinishedHandler = onFinished
        
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            // Продолжаем даже если система не дала сменить категорию
        }
        
        speechLanguage = Self.detectSpeechLocale(for: spokenText, fallback: localeIdentifier)
        remainingSpeech = SpeechChunks.split(spokenText)[...]
        isSpeaking = true
        phase = .speaking
        startSpeakingPulse()
        speakNextChunk()
    }

    private func speakNextChunk() {
        guard let text = remainingSpeech.popFirst() else { return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: speechLanguage)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.04
        utterance.pitchMultiplier = 1.0
        utterance.preUtteranceDelay = 0.08
        
        activeUtterance = utterance
        synthesizer.speak(utterance)
    }
    
    func stopSpeaking() {
        activeUtterance = nil
        remainingSpeech = []
        speechFinishedHandler = nil
        speakingPulseTask?.cancel()
        speakingPulseTask = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
        if phase == .speaking {
            phase = .idle
        }
        resetWaveLevels()
        deactivateAudioSessionIfIdle()
    }
    
    func cancelAll() {
        silenceTimerTask?.cancel()
        silenceTimerTask = nil
        speakingPulseTask?.cancel()
        speakingPulseTask = nil
        autoSubmitHandler = nil
        activeUtterance = nil
        remainingSpeech = []
        speechFinishedHandler = nil
        autoSubmitEnabled = false
        
        stopAudioEngineOnly()
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isRecording = false
        isSpeaking = false
        phase = .idle
        recognizedText = ""
        resetWaveLevels()
        deactivateAudioSessionIfIdle()
    }
    
    // MARK: - AVSpeechSynthesizerDelegate
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.activeUtterance === utterance else { return }
            self.activeUtterance = nil
            if !self.remainingSpeech.isEmpty {
                self.speakNextChunk()
                return
            }
            self.remainingSpeech = []
            self.speakingPulseTask?.cancel()
            self.speakingPulseTask = nil
            self.isSpeaking = false
            self.resetWaveLevels()
            if self.phase == .speaking { self.phase = .idle }
            self.deactivateAudioSessionIfIdle()
            let callback = self.speechFinishedHandler
            self.speechFinishedHandler = nil
            callback?()
        }
    }
    
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.activeUtterance === utterance else { return }
            self.activeUtterance = nil
            self.remainingSpeech = []
            self.speakingPulseTask?.cancel()
            self.speakingPulseTask = nil
            self.isSpeaking = false
            self.resetWaveLevels()
            if self.phase == .speaking {
                self.phase = .idle
            }
            self.speechFinishedHandler = nil
        }
    }
    
    // MARK: - Внутренние хелперы аудио и анимации волны
    private func scheduleSilenceCommit() {
        silenceTimerTask?.cancel()
        silenceTimerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_700_000_000)
            guard !Task.isCancelled, let self, self.isRecording else { return }
            let trimmed = self.recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.count >= 2 {
                self.commitRecognizedSpeech()
            }
        }
    }
    
    private func commitRecognizedSpeech() {
        let handler = autoSubmitHandler
        let text = stopListening()
        guard !text.isEmpty else { return }
        handler?(text)
    }
    
    private func stopAudioEngineOnly() {
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        recognitionGeneration = UUID()
        if hasInputTap {
            audioEngine.inputNode.removeTap(onBus: 0)
            hasInputTap = false
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
    }
    
    private func deactivateAudioSessionIfIdle() {
        guard !isRecording && !isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    
    private func updateLiveLevels(with level: CGFloat) {
        guard isRecording, Date().timeIntervalSince(lastLevelUpdate) >= 0.08 else { return }
        lastLevelUpdate = Date()
        // Плавное сглаживание без дёргания
        audioLevel = audioLevel * 0.45 + level * 0.55
        var shifted = barLevels
        if !shifted.isEmpty {
            shifted.removeFirst()
            let clamped = min(max(0.14 + level * 0.86, 0.14), 1.0)
            shifted.append(clamped)
            barLevels = shifted
        }
    }
    
    private func startSpeakingPulse() {
        speakingPulseTask?.cancel()
        speakingPulseTask = Task { @MainActor [weak self] in
            var tick: Double = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 85_000_000)
                guard !Task.isCancelled, let self, self.isSpeaking else { break }
                tick += 0.55
                let base = 0.35 + 0.30 * abs(sin(tick))
                self.audioLevel = CGFloat(base)
                self.barLevels = (0..<9).map { idx in
                    let wave = 0.22 + 0.65 * abs(sin(tick + Double(idx) * 0.55))
                    return CGFloat(min(max(wave, 0.16), 1.0))
                }
            }
        }
    }
    
    private func resetWaveLevels() {
        audioLevel = 0.0
        barLevels = Array(repeating: 0.14, count: 9)
    }
    
    private nonisolated static func computeNormalizedLevel(from buffer: AVAudioPCMBuffer) -> CGFloat {
        guard let channelData = buffer.floatChannelData?[0] else { return 0.0 }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return 0.0 }
        
        var sumSquares: Float = 0.0
        for i in 0..<frameLength {
            let s = channelData[i]
            sumSquares += s * s
        }
        let rms = sqrt(sumSquares / Float(frameLength))
        let db = 20.0 * log10(max(rms, 0.00001))
        let normalized = (db + 50.0) / 42.0
        return CGFloat(min(max(normalized, 0.0), 1.0))
    }
    
    private static func detectSpeechLocale(for text: String, fallback: String) -> String {
        let cyrillicCount = text.unicodeScalars.filter { (0x0400...0x04FF).contains($0.value) }.count
        let latinCount = text.unicodeScalars.filter {
            (0x0041...0x005A).contains($0.value) || (0x0061...0x007A).contains($0.value)
        }.count
        if cyrillicCount > latinCount {
            return "ru-RU"
        } else if latinCount > cyrillicCount * 2 {
            return "en-US"
        }
        return fallback
    }
    
    private static func cleanMarkdownForSpeech(_ raw: String) -> String {
        var text = raw
        // Убираем многострочные блоки кода, чтобы синтезатор не читал скобки и синтаксис
        text = text.replacingOccurrences(
            of: #"```[\s\S]*?```"#,
            with: " ",
            options: .regularExpression
        )
        text = text.replacingOccurrences(
            of: #"\[([^\]]+)\]\([^)]+\)"#,
            with: "$1",
            options: .regularExpression
        )
        let tokensToStrip = ["**", "__", "##", "###", "#", "`", "|", "---", "⚠️"]
        for tok in tokensToStrip {
            text = text.replacingOccurrences(of: tok, with: " ")
        }
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed
    }
}
