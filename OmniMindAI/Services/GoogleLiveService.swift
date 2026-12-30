import Foundation
import AVFoundation
import Combine

/// The BYOK Live path is independent of the existing speech-to-text pipeline.
/// No microphone frames are transmitted before the user explicitly starts it.
@MainActor
final class GoogleLiveService: ObservableObject {
    @Published private(set) var status = "Готов к подключению"
    @Published private(set) var connectionTime: Double?
    private var connectionStart = 0.0
    private var pauseDuringPlayback = false
    @Published private(set) var isConnected = false
    @Published private(set) var isConnecting = false
    @Published private(set) var isMicActive = false
    @Published private(set) var inputText = ""
    @Published private(set) var outputText = ""
    @Published private(set) var error: String?
    @Published private(set) var isPlaying = false
    var onTurn: ((String, String) -> Void)?
    private var socket: URLSessionWebSocketTask?
    private var reader: Task<Void, Never>?, writer: Task<Void, Never>?, timeout: Task<Void, Never>?
    private var continuation: AsyncStream<Data>.Continuation?
    private var audioEngine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var tapInstalled = false
    private var ownsAudioSession = false
    private var muted = false
    private var pendingBuffers = 0
    private var playbackID = UUID()
    private var sessionID = UUID()
    private var transcript = LiveTranscriptBuffer()
    private var transcriptTimer: Task<Void, Never>?
    private var previewOnly = false
    private var previewCompleted = false
    private let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false)!

    func start(engine: LiveEngineChoice, key: String, targetLanguage: String, voice: String = "Default", context: String = "", allowInterruption: Bool = true, preview: Bool = false) async {
        connectionTime = nil; pauseDuringPlayback = !allowInterruption && !engine.isTranslation
        stop(); error = nil; inputText = ""; outputText = ""; transcript = LiveTranscriptBuffer()
        previewOnly = preview; previewCompleted = false; if preview { muted = false }
        guard engine != .classic else { return }
        let apiKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else { error = "Добавьте собственный ключ Google API в настройках или выберите классический движок."; return }
        let id = sessionID
        isConnecting = true; status = preview ? "Подключение для предпрослушивания…" : "Доступ к микрофону…"
        let allowed = preview ? true : await AVAudioApplication.requestRecordPermission()
        guard sessionID == id else { return }
        guard allowed else { fail("Нет разрешения на микрофон."); return }
        var request = URLRequest(url: URL(string: "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent")!)
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = 30
        let ws = URLSession.shared.webSocketTask(with: request)
        connectionStart = ProcessInfo.processInfo.systemUptime
        socket = ws; ws.resume(); status = "Подключение к \(engine.title)…"
        timeout = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard !Task.isCancelled, let self, self.sessionID == id, !self.isConnected else { return }
            self.fail("Google Live не подтвердил подключение. Проверьте сеть и доступность модели.")
        }
        reader = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.send(GoogleLiveProtocol.setup(engine: engine, targetLanguage: targetLanguage, voice: voice, context: preview ? "" : context, allowInterruption: allowInterruption), via: ws)
                while !Task.isCancelled && self.sessionID == id {
                    let message = try await ws.receive()
                    let data: Data
                    switch message { case .data(let d): data = d; case .string(let s): data = Data(s.utf8); @unknown default: continue }
                    guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                    let event = GoogleLiveProtocol.parse(obj)
                    try self.handle(event, id: id, ws: ws)
                    if event.ready && self.previewOnly && self.isConnected {
                        try await self.send(["realtimeInput": ["text": "Произнеси только: Привет! Это голосовой помощник Омни. Рад нашему знакомству."]], via: ws)
                    }
                }
            } catch {
                guard !Task.isCancelled, self.sessionID == id else { return }
                self.fail("Google Live: \(APIErrorMapper.humanReadable(error)). Выберите другой движок или повторите подключение.")
            }
        }
    }
    private func send(_ object: [String: Any], via ws: URLSessionWebSocketTask) async throws {
        let data = try JSONSerialization.data(withJSONObject: object)
        guard let json = String(data: data, encoding: .utf8) else { throw URLError(.cannotParseResponse) }
        try await ws.send(.string(json))
    }
    private func handle(_ event: GoogleLiveProtocol.Event, id: UUID, ws: URLSessionWebSocketTask) throws {
        guard sessionID == id else { return }
        if let e = event.error { fail(e + ". Проверьте ключ, квоту и доступ к модели."); return }
        if event.goAway { fail("Google завершает Live-сессию. Подключитесь снова."); return }
        if event.ready && !isConnected {
            timeout?.cancel(); timeout = nil
            connectionTime = ProcessInfo.processInfo.systemUptime - connectionStart
            try configureAudio()
            isConnecting = false; isConnected = true; status = "Слушаю"
            if previewOnly {
                status = "Предпрослушивание"
                timeout = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                    guard !Task.isCancelled, let self, self.sessionID == id else { return }
                    self.fail("Предпрослушивание не завершилось. Проверьте поддержку голоса.")
                }
            } else { startMicrophone(ws: ws, id: id) }
        }
        if event.interrupted { flushPlayback() }
        if let pair = transcript.accept(input: event.input, output: event.output, ended: event.turnComplete,
                                        interrupted: event.interrupted, now: ProcessInfo.processInfo.systemUptime),
           !previewOnly {
            onTurn?(pair.0, pair.1)
        }
        inputText = transcript.input
        outputText = transcript.output
        if !event.input.isEmpty || !event.output.isEmpty || event.interrupted || event.turnComplete {
            transcriptTimer?.cancel()
            if !previewOnly && transcript.readyForLateCommit {
                transcriptTimer = Task { [weak self] in
                    do { try await Task.sleep(nanoseconds: 850_000_000) } catch { return }
                    guard let self, self.sessionID == id, let pair = self.transcript.commit() else { return }
                    self.onTurn?(pair.0, pair.1)
                }
            }
        }
        if !muted && !event.interrupted { for data in event.audio { play(data) } }
        if event.turnComplete && previewOnly {
            previewCompleted = true
            if pendingBuffers == 0 { stop() }; return
        }
    }
    private func configureAudio() throws {
        let session = AVAudioSession.sharedInstance()
        if previewOnly { try session.setCategory(.playback, mode: .default) }
        else { try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth]) }
        try session.setActive(true); ownsAudioSession = true
        let engine = AVAudioEngine(), node = AVAudioPlayerNode()
        audioEngine = engine; player = node
        // Voice processing helps prevent the model hearing its own output.
        if !previewOnly {
            try engine.inputNode.setVoiceProcessingEnabled(true)
            guard engine.inputNode.isVoiceProcessingEnabled, engine.outputNode.isVoiceProcessingEnabled else {
                throw NSError(domain: "GoogleLive", code: 1, userInfo: [NSLocalizedDescriptionKey: "Не удалось включить двустороннюю голосовую обработку iOS."])
            }
        }
        engine.attach(node); engine.connect(node, to: engine.mainMixerNode, format: outputFormat)
        engine.prepare(); try engine.start(); node.play()
    }
    private func startMicrophone(ws: URLSessionWebSocketTask, id: UUID) {
        guard let engine = audioEngine, !tapInstalled else { return }
        let input = engine.inputNode, source = input.outputFormat(forBus: 0)
        guard source.sampleRate > 0, source.channelCount > 0,
              let dest = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: source, to: dest) else { fail("Не удалось настроить PCM 16 кГц."); return }
        let stream = AsyncStream<Data>(bufferingPolicy: .bufferingNewest(12)) { self.continuation = $0 }
        guard let sink = continuation else { return }
        input.installTap(onBus: 0, bufferSize: 2048, format: source) { buffer, _ in
            let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * 16000 / source.sampleRate)) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: dest, frameCapacity: capacity) else { return }
            var supplied = false, err: NSError?
            let result = converter.convert(to: out, error: &err) { _, flag in
                if supplied { flag.pointee = .noDataNow; return nil }
                supplied = true; flag.pointee = .haveData; return buffer
            }
            guard result != .error, err == nil, out.frameLength > 0, let ptr = out.int16ChannelData?[0] else { return }
            sink.yield(Data(bytes: ptr, count: Int(out.frameLength)*2))
        }
        tapInstalled = true; isMicActive = true; status = "Слушаю"
        writer = Task { [weak self] in
            do {
                for await data in stream {
                    guard let self, !Task.isCancelled, self.sessionID == id else { return }
                    if self.pauseDuringPlayback && self.isPlaying { continue }
                    try await self.send(GoogleLiveProtocol.audio(data), via: ws)
                }
                if let self, !Task.isCancelled, self.sessionID == id { try await self.send(GoogleLiveProtocol.audioEnd, via: ws) }
            } catch {
                if let self, !Task.isCancelled, self.sessionID == id { self.fail("Не удалось передать звук. Подключитесь снова.") }
            }
        }
    }
    func toggleMicrophone() async {
        guard isConnected, !previewOnly, let ws = socket else { return }
        if isMicActive {
            removeTap(); status = "Микрофон выключен"
            await writer?.value
            writer = nil
        } else {
            guard writer == nil else { return }
            startMicrophone(ws: ws, id: sessionID)
        }
    }
    func setMuted(_ value: Bool) { muted = value; if value { flushPlayback() } }
    private func removeTap() {
        if tapInstalled { audioEngine?.inputNode.removeTap(onBus: 0); tapInstalled = false }
        continuation?.finish(); continuation = nil; isMicActive = false
    }
    private func play(_ data: Data) {
        let count = data.count/2
        guard count > 0, count <= 240000, pendingBuffers < 64, let player,
              let buffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: AVAudioFrameCount(count)), let target = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(count)
        data.withUnsafeBytes { bytes in
            for i in 0..<count { target[i] = Float(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: i*2, as: Int16.self))) / 32768 }
        }
        let id = playbackID; pendingBuffers += 1; isPlaying = true
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.playbackID == id else { return }
                self.pendingBuffers = max(0, self.pendingBuffers-1); self.isPlaying = self.pendingBuffers > 0
                if self.previewOnly && self.previewCompleted && self.pendingBuffers == 0 { self.stop() }
            }
        }
        if !player.isPlaying { player.play() }
    }
    private func flushPlayback() { playbackID = UUID(); player?.stop(); pendingBuffers = 0; isPlaying = false }
    private func fail(_ message: String) { stop(); error = message; status = "Соединение прервано" }
    func stop() {
        transcriptTimer?.cancel()
        transcriptTimer = nil
        if !previewOnly, let pair = transcript.commit() { onTurn?(pair.0, pair.1) }
        transcript = LiveTranscriptBuffer()
        sessionID = UUID(); timeout?.cancel(); timeout = nil; reader?.cancel(); reader = nil; writer?.cancel(); writer = nil
        removeTap(); socket?.cancel(with: .normalClosure, reason: nil); socket = nil
        flushPlayback(); audioEngine?.stop(); audioEngine = nil; player = nil
        if ownsAudioSession { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation); ownsAudioSession = false }
        isConnected = false; isConnecting = false; status = "Готов к подключению"
    }
}
