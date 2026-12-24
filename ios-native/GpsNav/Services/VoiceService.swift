import AVFoundation
import AudioToolbox
import Foundation

enum VoiceStyle: String, Codable, CaseIterable, Identifiable {
    case relaxing
    case natural
    case rapid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .relaxing: return "Rilassante"
        case .natural: return "Naturale"
        case .rapid: return "Rapida"
        }
    }

    var rate: Float {
        switch self {
        case .relaxing: return 0.465
        case .natural: return 0.50
        case .rapid: return 0.545
        }
    }

    var pitch: Float {
        switch self {
        case .relaxing: return 0.99
        case .natural: return 1.0
        case .rapid: return 1.0
        }
    }
}

struct ItalianVoiceOption: Identifiable, Hashable {
    var id: String
    var name: String
    var language: String
    var qualityTitle: String
    var isFemale: Bool
    var rank: Int
}

final class VoiceService: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var sessionReady = false
    private var deactivateWhenIdle = false
    private var selectedIdentifier: String?
    private var style: VoiceStyle = .relaxing

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func apply(settings: AppSettings) {
        selectedIdentifier = settings.voiceIdentifier
        style = settings.voiceStyle
    }

    func italianVoices() -> [ItalianVoiceOption] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix("it") }
            .map { voice in
                ItalianVoiceOption(
                    id: voice.identifier,
                    name: voice.name,
                    language: voice.language,
                    qualityTitle: Self.qualityTitle(voice.quality),
                    isFemale: voice.gender == .female,
                    rank: Self.rank(voice)
                )
            }
            .sorted { lhs, rhs in
                if lhs.rank != rhs.rank { return lhs.rank > rhs.rank }
                return lhs.name < rhs.name
            }
    }

    func hasHighQualityItalianVoice() -> Bool {
        AVSpeechSynthesisVoice.speechVoices().contains {
            $0.language.lowercased().hasPrefix("it") && ($0.quality == .enhanced || $0.quality == .premium)
        }
    }

    func prepareSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try session.setActive(true, options: [])
            sessionReady = true
        } catch {
            sessionReady = false
        }
    }

    func deactivateSession() {
        deactivateWhenIdle = false
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        sessionReady = false
    }

    func speak(_ text: String, interrupt: Bool = false) {
        let trimmed = polish(text)
        guard !trimmed.isEmpty else { return }
        if !sessionReady {
            prepareSession()
        }
        deactivateWhenIdle = true
        if interrupt {
            synthesizer.stopSpeaking(at: .word)
        }
        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = resolvedVoice()
        utterance.rate = style.rate
        utterance.pitchMultiplier = style.pitch
        utterance.preUtteranceDelay = 0.08
        utterance.postUtteranceDelay = 0.10
        utterance.volume = 1.0
        synthesizer.speak(utterance)
    }

    func preview() {
        speak("Ciao, sono la tua guida. Tra 200 metri, gira a destra con calma.", interrupt: true)
    }

    func playAlertSound() {
        AudioServicesPlaySystemSound(1057)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finishIfIdle()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finishIfIdle()
    }

    private func finishIfIdle() {
        guard deactivateWhenIdle, !synthesizer.isSpeaking else { return }
        deactivateWhenIdle = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        sessionReady = false
    }

    private func resolvedVoice() -> AVSpeechSynthesisVoice? {
        if let selectedIdentifier,
           let selected = AVSpeechSynthesisVoice(identifier: selectedIdentifier) {
            return selected
        }
        if let best = italianVoices().first {
            return AVSpeechSynthesisVoice(identifier: best.id)
        }
        return AVSpeechSynthesisVoice(language: "it-IT")
    }

    private func polish(_ text: String) -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.hasSuffix(".") && !value.hasSuffix("!") && !value.hasSuffix("?") {
            value += "."
        }
        return value
    }

    private static func qualityTitle(_ quality: AVSpeechSynthesisVoiceQuality) -> String {
        switch quality {
        case .premium: return "Premium"
        case .enhanced: return "Avanzata"
        default: return "Standard"
        }
    }

    private static func rank(_ voice: AVSpeechSynthesisVoice) -> Int {
        var score = 0
        if voice.language == "it-IT" {
            score += 1000
        } else if voice.language.lowercased().hasPrefix("it") {
            score += 400
        }
        switch voice.quality {
        case .premium: score += 300
        case .enhanced: score += 200
        default: score += 40
        }
        if voice.gender == .female {
            score += 90
        }
        let name = voice.name.lowercased()
        if name.contains("federica") || name.contains("emma") || name.contains("alice") {
            score += 50
        }
        if name.contains("siri"), voice.gender == .female {
            score += 35
        }
        return score
    }
}
