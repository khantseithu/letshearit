import AVFoundation
import Combine
import Foundation

@MainActor
@main
enum SpeechPlayerChecks {
    static func main() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "letshearit-silence-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try writeSilence(to: url, duration: 1.2)

        let player = SpeechPlayer()
        let started = Date()
        var finishedAt: Date?
        try player.play(url, rate: 1) { finishedAt = Date() }
        while finishedAt == nil { try await Task.sleep(for: .milliseconds(20)) }

        let elapsed = finishedAt!.timeIntervalSince(started)
        guard elapsed >= 1.1 else {
            fatalError("Playback completion fired early after \(elapsed)s for a 1.2s audio file.")
        }
        print("Playback completion waited \(String(format: "%.2f", elapsed))s for 1.2s of silent audio.")

        var interrupted = false
        var finishedAfterInterruption = false
        player.onOutputConfigurationChange = { interrupted = true }
        try player.play(url, rate: 1) { finishedAfterInterruption = true }
        try await Task.sleep(for: .milliseconds(200))
        player.handleEngineConfigurationChange()
        guard interrupted, !player.isPlaying else {
            fatalError("An output change did not pause active playback.")
        }
        try await Task.sleep(for: .milliseconds(1_200))
        guard !finishedAfterInterruption else {
            fatalError("A route change incorrectly advanced to the next sentence.")
        }
        print("Output changes pause at the current sentence without advancing.")

        var resumedSentenceFinished = false
        try player.play(url, rate: 1) { resumedSentenceFinished = true }
        while !resumedSentenceFinished { try await Task.sleep(for: .milliseconds(20)) }
        print("Playback can restart after the audio graph is reconfigured.")
    }

    private static func writeSilence(to url: URL, duration: TimeInterval) throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let settings = format.settings
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(duration * format.sampleRate))!
        buffer.frameLength = buffer.frameCapacity
        buffer.floatChannelData![0].initialize(repeating: 0, count: Int(buffer.frameLength))
        try file.write(from: buffer)
    }
}
