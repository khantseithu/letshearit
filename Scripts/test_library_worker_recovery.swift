import AppKit
import Foundation

@MainActor
@main
enum LibraryWorkerRecoveryChecks {
    static func main() async throws {
        let support = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LETSHEARIT_SUPPORT"]!, isDirectory: true)
        let store = try LibraryStore(supportDirectory: support)
        let book = Book(id: UUID(), title: "Retry book", author: "", format: "EPUB",
                        sourcePath: support.appending(path: "book.epub").path, importedAt: Date(),
                        chapters: [BookChapter(id: 0, title: "Chapter 1", text: "First sentence. Second sentence.")],
                        voice: "af_heart", progress: 0)
        try store.insert(book)

        let model = LibraryModel()
        model.togglePlayback()
        guard model.isPreparing else { fatalError("Playback did not enter preparation.") }
        let originalSentence = model.currentSentence

        model.receive(LocalSpeechWorker.Event(type: "error", id: nil, state: nil, path: nil,
                                               duration: nil, message: "Simulated worker crash", progress: nil,
                                               modelInstalled: nil, modelSizeBytes: nil, modelDestination: nil))
        guard !model.isPreparing, model.currentSentence == originalSentence else {
            fatalError("Worker failure did not stop preparation at the same sentence.")
        }

        model.togglePlayback()
        guard model.isPreparing else { fatalError("Retry did not re-enter preparation.") }
        let commandLog = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LETSHEARIT_ROOT"]!)
            .appending(path: "commands.log")
        let deadline = Date().addingTimeInterval(3)
        var requests: [String] = []
        while Date() < deadline {
            let lines = (try? String(contentsOf: commandLog, encoding: .utf8))?.components(separatedBy: "\n") ?? []
            requests = lines.filter { $0.contains("\"command\":\"generate\"") }
            if requests.count == 2 {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        guard requests.count == 2 else { fatalError("The initial request and retry were not both sent.") }
        let retriedID = requestID(in: requests[0])
        guard retriedID == requestID(in: requests[1]) else { fatalError("Retry changed the sentence request ID.") }

        model.seek(to: 1)
        model.changeVoice("af_bella")
        let alignmentDeadline = Date().addingTimeInterval(3)
        var allLines: [String] = []
        while Date() < alignmentDeadline {
            allLines = (try? String(contentsOf: commandLog, encoding: .utf8))?.components(separatedBy: "\n") ?? []
            requests = allLines.filter { $0.contains("\"command\":\"generate\"") }
            if requests.count == 4 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        guard requests.count == 4 else { fatalError("Seek and voice change did not send fresh requests.") }
        let oldSentenceID = requestID(in: requests[2])
        let changedVoiceID = requestID(in: requests[3])
        guard oldSentenceID != changedVoiceID else { fatalError("Voice change reused incompatible speech.") }
        guard allLines.contains(where: { $0.contains("\"command\":\"cancel\"") && $0.contains(retriedID) }),
              allLines.contains(where: { $0.contains("\"command\":\"cancel\"") && $0.contains(oldSentenceID) }) else {
            fatalError("Seek and voice change did not cancel their obsolete requests.")
        }

        let staleAudio = support.appending(path: "stale-audio.wav")
        try Data("stale result".utf8).write(to: staleAudio)
        model.receive(LocalSpeechWorker.Event(type: "audio", id: oldSentenceID, state: nil, path: staleAudio.path,
                                               duration: 1, message: nil, progress: nil,
                                               modelInstalled: nil, modelSizeBytes: nil, modelDestination: nil))
        guard !FileManager.default.fileExists(atPath: staleAudio.path), model.currentSentence == 1,
              !model.player.isPlaying else {
            fatalError("A late result from an obsolete request affected the reader.")
        }

        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.willSleepNotification, object: nil)
        try await Task.sleep(for: .milliseconds(50))
        guard !model.isPreparing, model.currentSentence == 1,
              try store.allBooks().first?.progress == 1 else {
            model.quit()
            fatalError("System sleep did not pause at and persist the current sentence.")
        }

        model.player.onOutputConfigurationChange?()
        guard model.errorMessage == "The audio output changed. Playback is paused at this sentence. Press Play to resume.",
              model.currentSentence == 1, !model.player.isPlaying else {
            model.quit()
            fatalError("An output change did not leave an actionable resume message at the same sentence.")
        }

        model.togglePlayback()
        guard model.isPreparing else { fatalError("Playback did not restart after the recoverable interruption.") }
        model.startSleepTimer(minutes: 0)
        try await Task.sleep(for: .milliseconds(50))
        guard model.sleepMinutes == nil, !model.isPreparing, model.currentSentence == 1,
              try store.allBooks().first?.progress == 1 else {
            model.quit()
            fatalError("Sleep timer expiry did not stop generation at the saved sentence.")
        }
        model.changeSpeechModel(.chatterbox)
        guard model.selectedBook?.voice == "chatterbox_default", model.worker.selectedModel == .chatterbox,
              !model.worker.isReady, !model.isPreparing,
              try store.allBooks().first?.voice == "chatterbox_default" else {
            fatalError("Changing the speech model did not pause and persist Chatterbox's default voice.")
        }
        model.quit()
        let restarted = LibraryModel()
        guard restarted.worker.selectedModel == .chatterbox,
              restarted.selectedBook?.voice == "chatterbox_default" else {
            fatalError("The saved Chatterbox model was not restored after restart.")
        }
        restarted.changeSpeechModel(.kokoro)
        guard restarted.selectedBook?.voice == "af_heart", restarted.worker.selectedModel == .kokoro else {
            fatalError("Switching back to Kokoro did not restore a compatible voice.")
        }
        restarted.quit()
        print("Worker retry, seek, voice, sleep, output changes, and model selection preserve progress.")
    }

    private static func requestID(in line: String) -> String {
        guard let marker = line.range(of: "\"id\":\""),
              let end = line[marker.upperBound...].firstIndex(of: "\"") else { fatalError("Worker request has no ID.") }
        return String(line[marker.upperBound..<end])
    }
}
