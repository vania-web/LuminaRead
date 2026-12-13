import AVFoundation

enum VoiceCatalog {
    private static let preferredRegions = [
        "uk": "uk-UA", "en": "en-US", "de": "de-DE", "fr": "fr-FR", "es": "es-ES",
        "it": "it-IT", "pl": "pl-PL", "pt": "pt-PT", "nl": "nl-NL", "zh": "zh-CN",
    ]

    /// Голоси мови: спочатку Premium та Enhanced.
    static func voices(for language: String) -> [AVSpeechSynthesisVoice] {
        let prefix = String(language.prefix(2)).lowercased()
        let region = preferredRegions[prefix]
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.lowercased().hasPrefix(prefix) && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { first, second in
                if first.quality.rawValue != second.quality.rawValue {
                    return first.quality.rawValue > second.quality.rawValue
                }
                if (first.language == region) != (second.language == region) { return first.language == region }
                return first.name < second.name
            }
    }

    static func voice(for language: String, preferredID: String?) -> AVSpeechSynthesisVoice? {
        if let preferredID, let voice = AVSpeechSynthesisVoice(identifier: preferredID) { return voice }
        let prefix = String(language.prefix(2)).lowercased()
        // Системний голос мови звучить краще за перший за абеткою, якщо поліпшених немає.
        if let best = voices(for: language).first, best.quality != .default { return best }
        return AVSpeechSynthesisVoice(language: preferredRegions[prefix] ?? language)
    }

    static func label(_ voice: AVSpeechSynthesisVoice) -> String {
        let quality: String
        switch voice.quality {
        case .premium: quality = " · Premium"
        case .enhanced: quality = " · Enhanced"
        default: quality = ""
        }
        return "\(voice.name) (\(voice.language))\(quality)"
    }

    /// Множник 0.7×–2.0× → шкала `AVSpeechUtterance.rate`.
    static func rate(forSpeed speed: Double) -> Float {
        let base = Double(AVSpeechUtteranceDefaultSpeechRate)
        let value = speed < 1 ? base * speed : base + (speed - 1) * 0.15
        return Float(value)
    }
}

/// Вимова окремих слів (картка словника та флеш-картки).
@MainActor
final class Pronouncer {
    static let shared = Pronouncer()
    private let synthesizer = AVSpeechSynthesizer()

    func speak(_ text: String, language: String) {
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = VoiceCatalog.voice(for: language, preferredID: nil)
        utterance.rate = VoiceCatalog.rate(forSpeed: 0.85)
        synthesizer.speak(utterance)
    }
}
