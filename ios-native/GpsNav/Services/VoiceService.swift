import AVFoundation
import AudioToolbox
import CoreLocation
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

final class VoiceService: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var clipQueue: [URL] = []
    private var sessionReady = false
    private var deactivateWhenIdle = false
    private var selectedIdentifier: String?
    private var style: VoiceStyle = .relaxing
    private var packId = "isabella"
    private var useSystemVoice = false
    private let clipGap: TimeInterval = 0.04

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func apply(settings: AppSettings) {
        selectedIdentifier = settings.voiceIdentifier
        style = settings.voiceStyle
        packId = settings.voicePackId
        useSystemVoice = settings.useSystemVoice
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
        stopPlayback()
        deactivateWhenIdle = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        sessionReady = false
    }

    func requestDeactivateWhenIdle() {
        deactivateWhenIdle = true
        finishIfIdle()
    }

    func speak(_ text: String, interrupt: Bool = false) {
        if useSystemVoice {
            speakSystem(text, interrupt: interrupt)
            return
        }
        speakClips(VoiceClipMapper.clips(forSpokenText: text), fallbackText: text, interrupt: interrupt)
    }

    func speakClips(_ clipIds: [String], fallbackText: String? = nil, interrupt: Bool = false) {
        if useSystemVoice {
            if let fallbackText {
                speakSystem(fallbackText, interrupt: interrupt)
            }
            return
        }
        let urls = clipIds.compactMap { VoicePackStore.clipURL(clipId: $0, packId: packId) }
        guard !urls.isEmpty else { return }
        if !sessionReady {
            prepareSession()
        }
        deactivateWhenIdle = true
        if interrupt {
            stopPlayback()
        }
        clipQueue.append(contentsOf: urls)
        if player?.isPlaying != true {
            playNextClip()
        }
    }

    func preview() {
        preview(packId: useSystemVoice ? nil : packId)
    }

    func preview(packId previewPackId: String?) {
        if let previewPackId {
            let previousPack = packId
            let previousSystem = useSystemVoice
            packId = previewPackId
            useSystemVoice = false
            if VoicePackStore.clipURL(clipId: "preview", packId: previewPackId) != nil {
                speakClips(["preview"], interrupt: true)
            } else {
                speakClips(["start", "in_200m", "turn_right"], interrupt: true)
            }
            packId = previousPack
            useSystemVoice = previousSystem
            return
        }
        speakSystem("Ciao, sono la tua guida. Tra 200 metri, gira a destra con calma.", interrupt: true)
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

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.asyncAfter(deadline: .now() + clipGap) { [weak self] in
            self?.playNextClip()
        }
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        DispatchQueue.main.async { [weak self] in
            self?.playNextClip()
        }
    }

    private func playNextClip() {
        guard !clipQueue.isEmpty else {
            player = nil
            finishIfIdle()
            return
        }
        let url = clipQueue.removeFirst()
        do {
            let next = try AVAudioPlayer(contentsOf: url)
            next.delegate = self
            next.volume = 1.0
            next.prepareToPlay()
            player = next
            next.play()
        } catch {
            playNextClip()
        }
    }

    private func stopPlayback() {
        clipQueue.removeAll()
        player?.stop()
        player = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func speakSystem(_ text: String, interrupt: Bool) {
        let trimmed = polish(text)
        guard !trimmed.isEmpty else { return }
        if !sessionReady {
            prepareSession()
        }
        deactivateWhenIdle = true
        if interrupt {
            stopPlayback()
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

    private func finishIfIdle() {
        let speaking = synthesizer.isSpeaking || player?.isPlaying == true || !clipQueue.isEmpty
        guard deactivateWhenIdle, !speaking else { return }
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

enum VoiceClipMapper {
    static func clips(forSpokenText text: String) -> [String] {
        let lowered = text.lowercased()
        if lowered.contains("ricalcolo") { return ["rerouting"] }
        if lowered.contains("destinazione") || lowered.contains("arrivato") || lowered.contains("buon arrivo") {
            return ["arrived"]
        }
        if lowered.contains("navigazione avviata") || lowered.contains("tutto pronto") {
            return ["start"]
        }
        if lowered.contains("autovelox") { return ["alert_speedcam"] }
        if lowered.contains("polizia") || lowered.contains("posto di blocco") { return ["alert_police"] }
        if lowered.contains("incidente") { return ["alert_accident"] }
        if lowered.contains("lavori") { return ["alert_roadwork"] }
        if lowered.contains("traffico") { return ["alert_traffic"] }
        if lowered.contains("attenzione") { return ["alert_hazard"] }
        return maneuverClips(instruction: text, distanceMeters: nil)
    }

    static func startClips(instruction: String, distanceMeters: CLLocationDistance) -> [String] {
        ["start"] + maneuverClips(instruction: instruction, distanceMeters: distanceMeters)
    }

    static func maneuverClips(instruction: String, distanceMeters: CLLocationDistance?) -> [String] {
        var clips: [String] = []
        if let distanceMeters, let distanceClip = distanceClip(for: distanceMeters) {
            clips.append(distanceClip)
        }
        clips.append(maneuverClip(for: instruction))
        return clips
    }

    static func distanceClip(for meters: CLLocationDistance) -> String? {
        switch meters {
        case ..<75: return "in_50m"
        case ..<150: return "in_100m"
        case ..<250: return "in_200m"
        case ..<400: return "in_300m"
        case ..<750: return "in_500m"
        case ..<1400: return "in_1km"
        default: return nil
        }
    }

    static func maneuverClip(for instruction: String) -> String {
        let text = instruction.lowercased()
        if text.contains("destinaz") || text.contains("arriv") || text.contains("arrive") {
            return "arrived"
        }
        if text.contains("inversione") || text.contains("u-turn") || text.contains("inversione a u") || text.contains("fare inversione") {
            return "uturn"
        }
        if text.contains("rotonda") || text.contains("rotatoria") || text.contains("roundabout") {
            return roundaboutClip(for: text)
        }
        if text.contains("stretta") && (text.contains("sinistra") || text.contains("left")) {
            return "sharp_left"
        }
        if text.contains("stretta") && (text.contains("destra") || text.contains("right")) {
            return "sharp_right"
        }
        if text.contains("sharp left") { return "sharp_left" }
        if text.contains("sharp right") { return "sharp_right" }
        if (text.contains("leggermente") || text.contains("slight")) && (text.contains("sinistra") || text.contains("left")) {
            return "slight_left"
        }
        if (text.contains("leggermente") || text.contains("slight")) && (text.contains("destra") || text.contains("right")) {
            return "slight_right"
        }
        if (text.contains("mantieni") || text.contains("tieni") || text.contains("keep")) && (text.contains("sinistra") || text.contains("left")) {
            return "keep_left"
        }
        if (text.contains("mantieni") || text.contains("tieni") || text.contains("keep")) && (text.contains("destra") || text.contains("right")) {
            return "keep_right"
        }
        if text.contains("sinistra") || text.contains("left") {
            return "turn_left"
        }
        if text.contains("destra") || text.contains("right") {
            return "turn_right"
        }
        if text.contains("uscita") || text.contains("exit") {
            return "exit_highway"
        }
        if text.contains("immett") || text.contains("rampa") || text.contains("merge") {
            return "merge"
        }
        return "keep_straight"
    }

    static func alertClip(for kind: ReportKind) -> String {
        switch kind {
        case .fixedCamera, .mobileCamera: return "alert_speedcam"
        case .police, .checkpoint: return "alert_police"
        case .accident: return "alert_accident"
        case .roadworks: return "alert_roadwork"
        case .trafficModerate, .trafficHeavy, .trafficStopped: return "alert_traffic"
        default: return "alert_hazard"
        }
    }

    private static func roundaboutClip(for text: String) -> String {
        if text.contains("prima") || text.contains("1ª") || text.contains("1a") || text.contains("1st") || text.contains("first") {
            return "roundabout_1"
        }
        if text.contains("seconda") || text.contains("2ª") || text.contains("2a") || text.contains("2nd") || text.contains("second") {
            return "roundabout_2"
        }
        if text.contains("terza") || text.contains("3ª") || text.contains("3a") || text.contains("3rd") || text.contains("third") {
            return "roundabout_3"
        }
        if text.contains("quarta") || text.contains("4ª") || text.contains("4a") || text.contains("4th") || text.contains("fourth") {
            return "roundabout_4"
        }
        if let match = text.range(of: #"\b([1-4])\b"#, options: .regularExpression) {
            switch text[match] {
            case "1": return "roundabout_1"
            case "2": return "roundabout_2"
            case "3": return "roundabout_3"
            case "4": return "roundabout_4"
            default: break
            }
        }
        return "roundabout_generic"
    }
}
