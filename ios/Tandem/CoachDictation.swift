import AVFoundation
import Foundation
import SwiftUI

/// Lets the patient speak their check-in instead of typing it.
///
/// Recording happens on the phone; the audio is then sent to the Tandem server,
/// which forwards it to ElevenLabs for transcription and returns text. The API
/// key stays on the server, as it does for the spoken replies.
///
/// PRIVACY, stated plainly because it differs from the coach's own voice:
/// synthesis only ever sends the app's words, but transcription cannot work
/// without sending the recording, so the patient's audio does leave the device.
/// The UI says so before it listens. Apple's on-device recogniser would avoid
/// that, and was tried first — it cannot initialise in the simulator, in either
/// on-device or server mode, so this path is what actually runs.
///
/// The transcript then goes through the same deterministic parser a typed
/// message does. Speaking changes how words arrive, not how they are read.
@Observable
@MainActor
final class CoachDictation {
    enum State: Equatable {
        case idle
        case listening
        case transcribing
        case denied(String)
        case unavailable(String)
    }

    private(set) var state: State = .idle
    private(set) var diagnostics: [String] = []

    var isListening: Bool { state == .listening }
    var isBusy: Bool { state == .listening || state == .transcribing }

    private var recorder: AVAudioRecorder?
    private var fileURL: URL?
    private let baseURL = URL(string: "http://127.0.0.1:8765")!

    private func note(_ line: String) {
        diagnostics.append(line)
        NSLog("TANDEM-MIC %@", line)
    }

    // MARK: - Record

    func start() async {
        guard !isBusy else { return }
        diagnostics = []

        guard await AVAudioApplication.requestRecordPermission() else {
            state = .denied("Allow microphone access in Settings to talk to the coach.")
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            // playAndRecord, because the coach speaks in the same conversation.
            try session.setCategory(.playAndRecord, mode: .spokenAudio,
                                    options: [.duckOthers, .defaultToSpeaker, .allowBluetooth])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("checkin-\(UUID().uuidString).m4a")
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
            ])
            guard recorder.record() else {
                throw NSError(domain: "Tandem", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "The microphone would not start."])
            }
            self.recorder = recorder
            self.fileURL = url
            state = .listening
            note("recording to \(url.lastPathComponent)")
        } catch {
            state = .unavailable("Could not start recording: \(error.localizedDescription)")
        }
    }

    /// Stops recording, transcribes, and returns the text. Nil if nothing usable.
    func stopAndTranscribe() async -> String? {
        guard state == .listening, let recorder, let url = fileURL else { return nil }
        recorder.stop()
        self.recorder = nil
        state = .transcribing
        defer { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }

        defer { try? FileManager.default.removeItem(at: url) }   // keep no audio around
        guard let audio = try? Data(contentsOf: url), audio.count > 1_000 else {
            note("recording was empty")
            state = .unavailable("That recording was too short. Hold on a moment longer.")
            return nil
        }
        note("recorded \(audio.count) bytes")

        var request = URLRequest(url: baseURL.appending(path: "api/voice/transcribe"),
                                 timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.httpBody = audio

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            if http.statusCode != 200 {
                let reason = (try? JSONDecoder().decode(Failure.self, from: data))?.error
                state = .unavailable(reason ?? "Transcription failed (\(http.statusCode)).")
                note(reason ?? "http \(http.statusCode)")
                return nil
            }
            let text = (try JSONDecoder().decode(Success.self, from: data)).text
                .trimmingCharacters(in: .whitespacesAndNewlines)
            note("heard: \(text)")
            state = .idle
            return text.isEmpty ? nil : text
        } catch {
            state = .unavailable("Speech server not reachable. Run `tandem serve`.")
            note("upload failed: \(error.localizedDescription)")
            return nil
        }
    }

    func cancel() {
        recorder?.stop()
        recorder = nil
        if let url = fileURL { try? FileManager.default.removeItem(at: url) }
        fileURL = nil
        state = .idle
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private struct Success: Decodable { let text: String }
    private struct Failure: Decodable { let error: String }
}
