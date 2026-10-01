import Foundation

@MainActor
@main
enum WorkerProcessChecks {
    static func main() async throws {
        let worker = LocalSpeechWorker()
        var receivedUnexpectedExit = false
        worker.onEvent = { event in
            if event.type == "error", event.message?.contains("stopped unexpectedly") == true {
                receivedUnexpectedExit = true
            }
        }

        worker.loadModel()
        let deadline = Date().addingTimeInterval(5)
        while !receivedUnexpectedExit && Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }

        guard receivedUnexpectedExit else {
            worker.stop()
            fatalError("An unexpected clean worker exit was not reported for retry.")
        }
        guard !worker.isReady, worker.state == "Local speech worker stopped unexpectedly" else {
            worker.stop()
            fatalError("The app still reports a terminated worker as ready.")
        }

        print("Unexpected worker exits are reported and clear readiness.")
        worker.stop()
    }
}
