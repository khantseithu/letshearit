import Foundation

@MainActor
@main
enum WorkerInstallChecks {
    static func main() async throws {
        let worker = LocalSpeechWorker()
        guard !worker.isRuntimeInstalled else { fatalError("The isolated worker runtime already exists.") }
        let expectedDestination = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HF_HUB_CACHE"]!, isDirectory: true)
            .appending(path: "models--mlx-community--Kokoro-82M-bf16", directoryHint: .isDirectory)
            .appending(path: "snapshots", directoryHint: .isDirectory)
            .appending(path: "a71e4d38b236d968966a2002c4c895dbd12b1c3c").path
        guard worker.modelDestination == expectedDestination else {
            fatalError("The first-launch model destination did not respect Hugging Face cache settings.")
        }
        var modelCheckReceived = false
        worker.onEvent = { event in
            if event.type == "model" { modelCheckReceived = true }
        }

        worker.installRuntime()
        let deadline = Date().addingTimeInterval(5)
        while !modelCheckReceived && Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        guard modelCheckReceived, !worker.isInstallingRuntime, worker.isRuntimeInstalled, !worker.isModelInstalled,
              worker.modelSizeBytes == 123, worker.modelDestination == "/tmp/local-model-cache" else {
            worker.stop()
            fatalError("Runtime setup did not trigger the follow-up local model check.")
        }
        print("Runtime installation checks the local model and reports its size and destination.")
        worker.stop()
    }
}
