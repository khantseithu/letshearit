import AVFoundation
import Combine
import CoreAudio
import Darwin
import Foundation

@MainActor
final class LocalSpeechWorker: ObservableObject {
    struct Event {
        let type: String
        let id: String?
        let state: String?
        let path: String?
        let duration: TimeInterval?
        let message: String?
        let progress: Double?
        let modelInstalled: Bool?
        let modelSizeBytes: Int64?
        let modelDestination: String?
    }

    @Published private(set) var state = "Runtime not installed"
    @Published private(set) var isReady = false
    @Published private(set) var isModelInstalled = false
    @Published private(set) var modelSizeBytes: Int64 = 389_410_807
    @Published private(set) var modelDestination = ""
    @Published private(set) var transferProgress: Double?
    @Published private(set) var isInstallingRuntime = false
    var onEvent: ((Event) -> Void)?
    private var process: Process?
    private var stoppingWorker = false
    private var input: FileHandle?
    private var outputPipe: Pipe?
    private var outputReadTask: Task<Void, Never>?
    private var pendingOutput = Data()

    init() {
        modelDestination = Self.expectedModelDestination()
        state = isRuntimeInstalled ? "Runtime installed · voice model not downloaded" : "Runtime not installed"
    }

    private var root: URL {
        if let configured = ProcessInfo.processInfo.environment["LETSHEARIT_ROOT"] {
            return URL(fileURLWithPath: configured, isDirectory: true)
        }
        if bundledRuntime != nil {
            return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appending(path: "LetsHearIt/SpeechRuntime", directoryHint: .isDirectory)
        }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
    private var bundledRuntime: URL? {
        guard ProcessInfo.processInfo.environment["LETSHEARIT_ROOT"] == nil,
              let resources = Bundle.main.resourceURL else { return nil }
        let runtime = resources.appending(path: "SpeechRuntime", directoryHint: .isDirectory)
        return FileManager.default.fileExists(atPath: runtime.appending(path: "Scripts/tts_worker.py").path) ? runtime : nil
    }
    private var python: URL { root.appending(path: ".venv/bin/python") }
    var isRuntimeInstalled: Bool { FileManager.default.isExecutableFile(atPath: python.path) }
    var modelLocationLabel: String { modelDestination.replacingOccurrences(of: NSHomeDirectory(), with: "~") }

    private static func expectedModelDestination() -> String {
        let environment = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let defaultCache = URL(fileURLWithPath: environment["XDG_CACHE_HOME"] ?? "\(home)/.cache")
            .appending(path: "huggingface", directoryHint: .isDirectory)
        let hfHomePath = NSString(string: environment["HF_HOME"] ?? defaultCache.path).expandingTildeInPath
        let hfHome = URL(fileURLWithPath: hfHomePath, isDirectory: true)
        let legacyCache = environment["HUGGINGFACE_HUB_CACHE"] ?? hfHome.appending(path: "hub").path
        let cachePath = NSString(string: environment["HF_HUB_CACHE"] ?? legacyCache).expandingTildeInPath
        return URL(fileURLWithPath: cachePath, isDirectory: true)
            .appending(path: "models--mlx-community--Kokoro-82M-bf16", directoryHint: .isDirectory)
            .appending(path: "snapshots", directoryHint: .isDirectory)
            .appending(path: "a71e4d38b236d968966a2002c4c895dbd12b1c3c").path
    }

    func installRuntime() {
        guard !isInstallingRuntime else { return }
        isInstallingRuntime = true
        state = "Installing local speech runtime…"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [(bundledRuntime ?? root).appending(path: "Scripts/setup-local-tts.sh").path, root.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let line = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in self?.state = line.trimmingCharacters(in: .whitespacesAndNewlines).suffix(120).description }
        }
        process.terminationHandler = { [weak self] process in
            output.fileHandleForReading.readabilityHandler = nil
            Task { @MainActor in
                self?.isInstallingRuntime = false
                if process.terminationStatus == 0 {
                    self?.state = "Runtime installed · checking local voice model…"
                    self?.checkModel()
                } else {
                    self?.state = "Runtime installation failed. Check that uv and Python 3.12 are available."
                }
            }
        }
        do { try process.run() }
        catch {
            isInstallingRuntime = false
            state = "Couldn’t start runtime setup: \(error.localizedDescription)"
        }
    }

    func downloadModel() {
        guard isRuntimeInstalled else {
            state = "Install the local speech runtime first."
            return
        }
        do {
            transferProgress = 0
            try startIfNeeded()
            state = "Downloading voice model…"
            send(["command": "download"])
        } catch { state = error.localizedDescription }
    }

    func checkModel() {
        guard isRuntimeInstalled else { return }
        state = "Checking local voice model…"
        do { try startIfNeeded(); state = "Checking local voice model…"; send(["command": "check"]) }
        catch { state = error.localizedDescription }
    }

    func loadModel() {
        guard isRuntimeInstalled else { state = "Install the local speech runtime first."; return }
        do { try startIfNeeded(); state = "Loading local voice…"; send(["command": "load"]) }
        catch { state = error.localizedDescription }
    }

    func generate(id: String, text: String, voice: String, outputDirectory: URL,
                  priority: String = "foreground") {
        do {
            try startIfNeeded()
            send(["command": "generate", "id": id, "text": text, "voice": voice,
                  "outputDirectory": outputDirectory.path, "priority": priority])
        } catch { state = error.localizedDescription; onEvent?(Event(type: "error", id: id, state: nil, path: nil, duration: nil, message: error.localizedDescription, progress: nil, modelInstalled: nil, modelSizeBytes: nil, modelDestination: nil)) }
    }

    func cancel(id: String) {
        send(["command": "cancel", "id": id])
    }

    func stop() {
        stoppingWorker = true
        if process?.isRunning == true {
            send(["command": "quit"])
            process?.terminate()
        }
        process = nil
        input = nil
        outputReadTask?.cancel()
        outputReadTask = nil
        outputPipe = nil
        isReady = false
        transferProgress = nil
        state = isModelInstalled ? "Voice model installed · ready to load" :
            (isRuntimeInstalled ? "Runtime installed · voice model not downloaded" : "Runtime not installed")
        stoppingWorker = false
    }

    private func startIfNeeded() throws {
        if process?.isRunning == true { return }
        stoppingWorker = false
        let worker = (bundledRuntime ?? root).appending(path: "Scripts/tts_worker.py")
        guard FileManager.default.isExecutableFile(atPath: python.path), FileManager.default.fileExists(atPath: worker.path) else {
            throw WorkerError.runtimeMissing
        }
        let process = Process()
        process.executableURL = python
        process.arguments = [worker.path]
        let inputPipe = Pipe()
        let outputPipe = Pipe()
        self.outputPipe = outputPipe
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        process.standardError = FileHandle.standardError
        let outputHandle = outputPipe.fileHandleForReading
        let outputDescriptor = outputHandle.fileDescriptor
        outputReadTask = Task.detached(priority: .userInitiated) { [weak self] in
            while !Task.isCancelled {
                var bytes = [UInt8](repeating: 0, count: 64 * 1_024)
                let count = bytes.withUnsafeMutableBytes { Darwin.read(outputDescriptor, $0.baseAddress, $0.count) }
                if count == 0 {
                    await self?.outputEnded()
                    break
                }
                if count < 0 {
                    if errno == EINTR { continue }
                    await self?.outputEnded()
                    break
                }
                await self?.consume(Data(bytes.prefix(count)))
            }
        }
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                guard let self, self.process === process else { return }
                self.process = nil
                self.isReady = false
                self.input = nil
                self.transferProgress = nil
                self.outputReadTask?.cancel()
                self.outputReadTask = nil
                self.outputPipe = nil
                if !self.stoppingWorker {
                    self.state = "Local speech worker stopped unexpectedly"
                    self.onEvent?(Event(type: "error", id: nil, state: nil, path: nil,
                                         duration: nil, message: "Local speech stopped unexpectedly. Try playback again.", progress: nil,
                                         modelInstalled: nil, modelSizeBytes: nil, modelDestination: nil))
                } else if self.state == "Voice model ready · offline" { self.state = "Local speech worker stopped" }
                self.stoppingWorker = false
            }
        }
        try process.run()
        self.process = process
        input = inputPipe.fileHandleForWriting
        state = "Starting local voice…"
    }

    private func outputEnded() {
        outputReadTask = nil
    }

    private func send(_ payload: [String: String]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload), let input else { return }
        try? input.write(contentsOf: data + Data([0x0a]))
    }

    private func consume(_ data: Data) {
        pendingOutput.append(data)
        while let newline = pendingOutput.firstIndex(of: 0x0a) {
            let line = pendingOutput.prefix(upTo: newline)
            pendingOutput.removeSubrange(...newline)
            guard let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] else { continue }
            let event = Event(type: object["type"] as? String ?? "", id: object["id"] as? String,
                              state: object["state"] as? String, path: object["path"] as? String,
                              duration: object["duration"] as? Double,
                              message: object["message"] as? String, progress: object["value"] as? Double,
                              modelInstalled: object["installed"] as? Bool,
                              modelSizeBytes: object["sizeBytes"] as? Int64,
                              modelDestination: object["destination"] as? String)
            if event.type == "ready" {
                isReady = true
                isModelInstalled = true
                transferProgress = nil
                modelSizeBytes = event.modelSizeBytes ?? modelSizeBytes
                modelDestination = event.modelDestination ?? modelDestination
                state = "Voice model ready · offline"
            }
            if event.type == "model" {
                isModelInstalled = event.modelInstalled ?? false
                modelSizeBytes = event.modelSizeBytes ?? modelSizeBytes
                modelDestination = event.modelDestination ?? ""
                state = isModelInstalled ? "Voice model installed · ready to load" : "Runtime installed · voice model not downloaded"
            }
            if event.type == "status", event.state != "waiting" { state = event.state == "downloading" ? "Downloading voice model…" : "Loading local voice…" }
            if event.type == "progress" { transferProgress = event.progress }
            if event.type == "error" {
                transferProgress = nil
                state = event.message ?? "Speech generation failed."
            }
            onEvent?(event)
        }
    }
}

@MainActor
final class SpeechPlayer: ObservableObject {
    @Published private(set) var isPlaying = false
    private(set) var playingURL: URL?
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private var completion: (() -> Void)?
    private var playbackToken = UUID()
    private var observations = Set<AnyCancellable>()
    private var outputDeviceObserver: DefaultOutputDeviceObserver?
    private var outputChangePausePending = false
    var onOutputConfigurationChange: (() -> Void)?

    init() {
        engine.attach(node)
        engine.attach(timePitch)
        engine.connect(node, to: timePitch, format: nil)
        engine.connect(timePitch, to: engine.mainMixerNode, format: nil)
        NotificationCenter.default.publisher(for: .AVAudioEngineConfigurationChange, object: engine)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.handleEngineConfigurationChange() }
            .store(in: &observations)
        outputDeviceObserver = DefaultOutputDeviceObserver { [weak self] in
            self?.handleEngineConfigurationChange()
        }
    }

    func play(_ url: URL, rate: Float, onFinish: @escaping () -> Void) throws {
        stop()
        outputChangePausePending = false
        let file = try AVAudioFile(forReading: url)
        if !engine.isRunning { try engine.start() }
        timePitch.rate = rate
        playbackToken = UUID()
        let token = playbackToken
        completion = onFinish
        playingURL = url
        node.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.finish(token: token) }
        }
        node.play()
        isPlaying = true
    }

    func setRate(_ rate: Float) { timePitch.rate = rate }

    func handleEngineConfigurationChange() {
        let wasPlaying = isPlaying
        if wasPlaying { stop() }
        engine.stop()
        engine.disconnectNodeOutput(node)
        engine.disconnectNodeOutput(timePitch)
        engine.connect(node, to: timePitch, format: nil)
        engine.connect(timePitch, to: engine.mainMixerNode, format: nil)
        if wasPlaying, !outputChangePausePending {
            outputChangePausePending = true
            onOutputConfigurationChange?()
        }
    }


    func stop() {
        playbackToken = UUID()
        node.stop()
        isPlaying = false
        completion = nil
        playingURL = nil
    }

    private func finish(token: UUID) {
        guard token == playbackToken else { return }
        isPlaying = false
        let callback = completion
        completion = nil
        playingURL = nil
        callback?()
    }
}

enum WorkerError: LocalizedError {
    case runtimeMissing
    var errorDescription: String? { "The local TTS runtime isn’t installed yet." }
}

private final class DefaultOutputDeviceObserver: @unchecked Sendable {
    private let listener: AudioObjectPropertyListenerBlock
    private let address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    init(handler: @escaping @MainActor @Sendable () -> Void) {
        listener = { _, _ in Task { @MainActor in handler() } }
        var address = address
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &address, .main, listener
        )
    }

    deinit {
        var address = address
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &address, .main, listener
        )
    }
}
