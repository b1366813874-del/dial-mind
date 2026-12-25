import AVFoundation
import Foundation
import Observation

@MainActor
@Observable
final class SpeechSpeaker: NSObject {
    private(set) var isSpeaking = false
    private(set) var speakingMessageID: UUID?

    @ObservationIgnored
    private let synthesizer = AVSpeechSynthesizer()

    @ObservationIgnored
    private var currentUtteranceID: ObjectIdentifier?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggleSpeak(_ text: String, messageID: UUID) {
        if isSpeaking && speakingMessageID == messageID {
            stop()
        } else {
            speak(text, messageID: messageID)
        }
    }

    func speak(_ text: String, messageID: UUID? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // Clear current utterance identity first so didCancel from interrupting the old utterance
        // does not tear down the new utterance's state or audio session.
        currentUtteranceID = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try audioSession.setActive(true)
        } catch {
            // Best-effort audio session activation on Simulator or restricted environments.
        }

        let utterance = AVSpeechUtterance(string: trimmed)
        let language = Self.containsCJK(trimmed) ? "zh-CN" : "en-US"
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        currentUtteranceID = ObjectIdentifier(utterance)
        speakingMessageID = messageID
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stop() {
        currentUtteranceID = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
        speakingMessageID = nil
        deactivateAudioSession()
    }

    private func deactivateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
        }
    }
}

extension SpeechSpeaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let finishedID = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard self.currentUtteranceID == finishedID else { return }
            self.currentUtteranceID = nil
            self.isSpeaking = false
            self.speakingMessageID = nil
            self.deactivateAudioSession()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let cancelledID = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard self.currentUtteranceID == cancelledID else { return }
            self.currentUtteranceID = nil
            self.isSpeaking = false
            self.speakingMessageID = nil
            self.deactivateAudioSession()
        }
    }
}
