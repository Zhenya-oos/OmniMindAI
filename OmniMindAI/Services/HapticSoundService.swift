import Foundation
import UIKit
import AVFoundation

@MainActor
final class HapticSoundService: ObservableObject {
    static let shared = HapticSoundService()
    
    @Published var isHapticsEnabled: Bool {
        didSet { UserDefaults.standard.set(isHapticsEnabled, forKey: "omnimind_haptics_enabled") }
    }
    @Published var isSoundEnabled: Bool {
        didSet { UserDefaults.standard.set(isSoundEnabled, forKey: "omnimind_sound_enabled") }
    }
    
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let softImpact = UIImpactFeedbackGenerator(style: .soft)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let selectionGen = UISelectionFeedbackGenerator()
    private let notificationGen = UINotificationFeedbackGenerator()
    
    private var players: [Cue: AVAudioPlayer] = [:]
    
    enum Cue: CaseIterable {
        case tap
        case send
        case receive
        case liveStart
        case liveStop
    }
    
    private init() {
        if UserDefaults.standard.object(forKey: "omnimind_haptics_enabled") == nil {
            self.isHapticsEnabled = true
        } else {
            self.isHapticsEnabled = UserDefaults.standard.bool(forKey: "omnimind_haptics_enabled")
        }
        
        if UserDefaults.standard.object(forKey: "omnimind_sound_enabled") == nil {
            self.isSoundEnabled = true
        } else {
            self.isSoundEnabled = UserDefaults.standard.bool(forKey: "omnimind_sound_enabled")
        }
        
        prepareSounds()
    }
    
    func tap() {
        if isHapticsEnabled {
            lightImpact.impactOccurred(intensity: 0.55)
        }
        play(.tap)
    }
    
    func select() {
        if isHapticsEnabled {
            selectionGen.selectionChanged()
        }
        play(.tap)
    }
    
    func sendMessage() {
        if isHapticsEnabled {
            mediumImpact.impactOccurred(intensity: 0.72)
        }
        play(.send)
    }
    
    func receiveMessage() {
        if isHapticsEnabled {
            softImpact.impactOccurred(intensity: 0.65)
        }
        play(.receive)
    }
    
    func liveStart() {
        if isHapticsEnabled {
            mediumImpact.impactOccurred(intensity: 0.85)
        }
        play(.liveStart)
    }
    
    func liveStop() {
        if isHapticsEnabled {
            lightImpact.impactOccurred(intensity: 0.7)
        }
        play(.liveStop)
    }
    
    func success() {
        if isHapticsEnabled {
            notificationGen.notificationOccurred(.success)
        }
    }
    
    func error() {
        if isHapticsEnabled {
            notificationGen.notificationOccurred(.error)
        }
    }
    
    // MARK: - Процедурные стеклянные UI-звуки (в памяти, без внешних ассетов)
    private func prepareSounds() {
        players[.tap] = makePlayer(notes: [(freq: 980, duration: 0.026, gain: 0.055)])
        players[.send] = makePlayer(notes: [
            (freq: 523.25, duration: 0.045, gain: 0.09),
            (freq: 783.99, duration: 0.065, gain: 0.085)
        ])
        players[.receive] = makePlayer(notes: [
            (freq: 659.25, duration: 0.055, gain: 0.08),
            (freq: 880.0, duration: 0.09, gain: 0.075)
        ])
        players[.liveStart] = makePlayer(notes: [
            (freq: 587.33, duration: 0.05, gain: 0.10),
            (freq: 880.0, duration: 0.09, gain: 0.10)
        ])
        players[.liveStop] = makePlayer(notes: [
            (freq: 783.99, duration: 0.05, gain: 0.09),
            (freq: 493.88, duration: 0.08, gain: 0.085)
        ])
    }
    
    private func play(_ cue: Cue) {
        guard isSoundEnabled else { return }
        // Используем .ambient, чтобы UI-звуки уважали беззвучный режим и не глушили музыку
        let session = AVAudioSession.sharedInstance()
        if session.category != .playAndRecord {
            try? session.setCategory(.ambient, options: [.mixWithOthers])
        }
        guard let player = players[cue] else { return }
        player.currentTime = 0
        player.play()
    }
    
    private func makePlayer(notes: [(freq: Double, duration: Double, gain: Double)]) -> AVAudioPlayer? {
        let wav = synthesizeWAV(notes: notes)
        guard let player = try? AVAudioPlayer(data: wav) else { return nil }
        player.prepareToPlay()
        return player
    }
    
    private func synthesizeWAV(notes: [(freq: Double, duration: Double, gain: Double)]) -> Data {
        let sampleRate = 44_100
        var pcmSamples: [Int16] = []
        
        for note in notes {
            let count = Int(Double(sampleRate) * note.duration)
            for i in 0..<count {
                let t = Double(i) / Double(sampleRate)
                let progress = Double(i) / Double(max(count, 1))
                let attack = min(progress / 0.12, 1.0)
                let decay = pow(1.0 - progress, 1.8)
                let env = attack * decay
                
                let fundamental = sin(2.0 * .pi * note.freq * t)
                let harmonic = 0.25 * sin(2.0 * .pi * (note.freq * 2.0) * t)
                let sample = (fundamental + harmonic) * note.gain * env
                let clamped = max(-1.0, min(1.0, sample))
                pcmSamples.append(Int16(clamped * Double(Int16.max)))
            }
        }
        
        let dataSize = UInt32(pcmSamples.count * 2)
        let chunkSize = UInt32(36 + dataSize)
        var wav = Data()
        
        func appendU16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { wav.append(contentsOf: $0) }
        }
        func appendU32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { wav.append(contentsOf: $0) }
        }
        
        wav.append(Data("RIFF".utf8))
        appendU32(chunkSize)
        wav.append(Data("WAVE".utf8))
        wav.append(Data("fmt ".utf8))
        appendU32(16)
        appendU16(1)
        appendU16(1)
        appendU32(UInt32(sampleRate))
        appendU32(UInt32(sampleRate * 2))
        appendU16(2)
        appendU16(16)
        wav.append(Data("data".utf8))
        appendU32(dataSize)
        
        pcmSamples.withUnsafeBufferPointer { buf in
            wav.append(UnsafeBufferPointer(
                start: UnsafeRawPointer(buf.baseAddress)?.assumingMemoryBound(to: UInt8.self),
                count: buf.count * 2
            ))
        }
        
        return wav
    }
}
