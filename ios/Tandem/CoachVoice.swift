import AVFoundation
import Foundation
import SwiftUI

/// Speaks the coach's own lines aloud.
///
/// Two paths, and the app does not care which it gets. It asks the server to
/// synthesise the line with ElevenLabs; if the server has no API key, cannot
/// reach the service, or is not running at all, it falls back to the
/// on-device synthesiser. The spoken words are identical either way, so a
/// missing key costs quality and nothing else.
///
/// Only assistant-authored lines are ever spoken. Patient-reported text is not
/// sent off the device for synthesis, which the server enforces too.
@Observable
@MainActor
final class CoachVoice: NSObject {
    enum Source: String {
        case elevenLabs = "ElevenLabs"
        case onDevice = "On-device voice"
        case idle = ""
    }

    private(set) var isSpeaking = false
    private(set) var lastSource: Source = .idle
    /// Set when the remote path failed, so the UI can say why it sounds different.
    private(set) var note: String?

    var enabled = false {
        didSet { if !enabled { stop() } }
    }

    private let synthesiser = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var speechTask: Task<Void, Never>?
    private let baseURL = URL(string: "http://127.0.0.1:8765")!

    override init() {
        super.init()
        synthesiser.delegate = self
    }

    func speak(_ line: String) {
        guard enabled else { return }
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stop()
        speechTask = Task { await speakRemote(text) }
    }

    func stop() {
        speechTask?.cancel()
        speechTask = nil
        player?.stop()
        player = nil
        if synthesiser.isSpeaking { synthesiser.stopSpeaking(at: .immediate) }
        isSpeaking = false
    }

    // MARK: - Remote first, on-device if that fails

    private func speakRemote(_ text: String) async {
        var request = URLRequest(url: baseURL.appending(path: "api/voice/speak"),
                                 timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "text": text, "assistantAuthored": true,
        ])

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard !Task.isCancelled else { return }
            guard let http = response as? HTTPURLResponse else {
                throw URLError(.badServerResponse)
            }
            guard http.statusCode == 200, !data.isEmpty else {
                // The server explains itself; show that rather than a generic error.
                let reason = (try? JSONDecoder().decode(ServerError.self, from: data))?.error
                throw VoiceError.unavailable(reason ?? "Speech service returned \(http.statusCode).")
            }
            try play(data)
            lastSource = .elevenLabs
            note = nil
        } catch {
            guard !Task.isCancelled else { return }
            let reason: String
            if case VoiceError.unavailable(let detail) = error {
                reason = detail
            } else {
                reason = "Speech server not reachable."
            }
            note = reason
            speakOnDevice(text)
        }
    }

    private func play(_ data: Data) throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try AVAudioSession.sharedInstance().setActive(true)
        let player = try AVAudioPlayer(data: data)
        player.delegate = self
        guard player.play() else { throw VoiceError.unavailable("Audio would not play.") }
        self.player = player
        isSpeaking = true
    }

    private func speakOnDevice(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.96
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        synthesiser.speak(utterance)
        lastSource = .onDevice
        isSpeaking = true
    }

    private struct ServerError: Decodable { let error: String }
    private enum VoiceError: Error { case unavailable(String) }
}

extension CoachVoice: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }
}

extension CoachVoice: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.isSpeaking = false }
    }
}
