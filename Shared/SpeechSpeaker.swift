import AVFoundation
import Foundation
import Observation
import DialMindCore

@MainActor
@Observable
final class SpeechSpeaker: NSObject {
    private(set) var isSpeaking = false
    private(set) var speakingMessageID: UUID?

    @ObservationIgnored
    private let synthesizer = AVSpeechSynthesizer()

    @ObservationIgnored
    private var pendingUtteranceIDs: Set<ObjectIdentifier> = []

    @ObservationIgnored
    private var isAudioSessionActive = false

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

    /// Appends a sentence to the speech queue without interrupting the same message's playback.
    /// Passing a different `messageID` clears the old queue first.
    func enqueue(_ sentence: String, messageID: UUID) {
        let cleaned = SentenceStreamSplitter.sanitizeForSpeech(sentence)
        guard !cleaned.isEmpty else { return }

        if isSpeaking && speakingMessageID != messageID {
            pendingUtteranceIDs.removeAll()
            if synthesizer.isSpeaking || synthesizer.isPaused {
                synthesizer.stopSpeaking(at: .immediate)
            }
        }

        activateAudioSessionIfNeeded()
        enqueueUtterance(cleaned, messageID: messageID)
    }

    func speak(_ text: String, messageID: UUID? = nil) {
        let sanitized = SentenceStreamSplitter.sanitizeForSpeech(text)
        let speakable = sanitized.isEmpty ? text.trimmingCharacters(in: .whitespacesAndNewlines) : sanitized
        guard !speakable.isEmpty else { return }

        // Clear tracked utterance IDs first so didCancel from interrupting previous speech
        // does not tear down the new utterance's state or audio session.
        pendingUtteranceIDs.removeAll()
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }

        activateAudioSessionIfNeeded()
        enqueueUtterance(speakable, messageID: messageID)
    }

    func stop() {
        pendingUtteranceIDs.removeAll()
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
        speakingMessageID = nil
        deactivateAudioSession()
    }

    private func enqueueUtterance(_ text: String, messageID: UUID?) {
        let utterance = AVSpeechUtterance(string: text)
        let language = Self.containsCJK(text) ? "zh-CN" : "en-US"
        utterance.voice = AVSpeechSynthesisVoice(language: language)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        pendingUtteranceIDs.insert(ObjectIdentifier(utterance))
        speakingMessageID = messageID
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    private func activateAudioSessionIfNeeded() {
        guard !isAudioSessionActive else { return }
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try audioSession.setActive(true)
            isAudioSessionActive = true
        } catch {
            // Best-effort audio session activation on Simulator or restricted environments.
        }
    }

    private func deactivateAudioSession() {
        isAudioSessionActive = false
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
            self.handleUtteranceCompleted(finishedID)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let cancelledID = ObjectIdentifier(utterance)
        Task { @MainActor in
            self.handleUtteranceCompleted(cancelledID)
        }
    }

    private func handleUtteranceCompleted(_ id: ObjectIdentifier) {
        guard pendingUtteranceIDs.remove(id) != nil else { return }
        if pendingUtteranceIDs.isEmpty {
            isSpeaking = false
            speakingMessageID = nil
            deactivateAudioSession()
        }
    }
}
