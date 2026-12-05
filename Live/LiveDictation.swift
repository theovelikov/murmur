import AVFoundation
import Observation

@MainActor
@Observable
final class LiveDictation {
    enum Phase {
        case idle
        case listening
        case finishing
    }

    enum Delivery {
        case whenFinished
        case asSpoken
    }

    private(set) var phase: Phase = .idle
    private(set) var level: Float = 0
    private(set) var errorMessage: String?
    private(set) var transcript = ""

    @ObservationIgnored var insert: (String) -> Void = { _ in }
    @ObservationIgnored private let delivery: Delivery
    @ObservationIgnored private let makeSource: () -> AudioSource
    @ObservationIgnored private let engine: SpeechEngine
    @ObservationIgnored private var writer: Task<Void, Never>?
    @ObservationIgnored private var finishing: Task<Void, Never>?

    init(delivery: Delivery, engine: SpeechEngine, source makeSource: @escaping () -> AudioSource) {
        self.delivery = delivery
        self.engine = engine
        self.makeSource = makeSource
    }

    var modelState: SpeechEngine.ModelState { engine.state }

    func warmUp() {
        engine.warmUp(vocabulary: Preferences.terms)
    }

    func toggle() async {
        if phase == .listening {
            await stop()
        } else {
            await start()
        }
    }

    func start() async {
        await finishing?.value
        guard phase == .idle else { return }
        errorMessage = nil
        transcript = ""
        Diagnostics.log("start: model \(engine.state)")
        phase = .listening
        MicRelease.request(.app)
        guard let chunks = await listenWithRetries() else {
            phase = .idle
            return
        }
        writer = Task { [weak self] in
            for await chunk in chunks {
                guard let self else { return }
                let words = chunk.trimmingCharacters(in: .whitespaces)
                transcript = transcript.isEmpty ? words : transcript + " " + words
                if delivery == .asSpoken { insert(words) }
            }
        }
    }

    func stop() async {
        guard phase == .listening else { return }
        phase = .finishing
        level = 0
        let work = Task { await finish() }
        finishing = work
        await work.value
        finishing = nil
    }

    private func finish() async {
        await engine.finishLive()
        await writer?.value
        writer = nil
        if delivery == .whenFinished, !transcript.isEmpty {
            insert(transcript)
        }
        Diagnostics.log("finished with \(transcript.split(separator: " ").count) words")
        transcript = ""
        phase = .idle
    }

    func fail(_ message: String) async {
        guard phase == .listening else { return }
        errorMessage = message
        await stop()
    }

    func cancel() {
        engine.cancel()
        writer?.cancel()
        writer = nil
        level = 0
        phase = .idle
    }

    private func listenWithRetries() async -> AsyncStream<String>? {
        do {
            let chunks = try await MicRelease.start(releasing: .app, while: { phase == .listening }) { try await listen() }
            Diagnostics.log("listening")
            return chunks
        } catch {
            if phase == .listening { errorMessage = error.localizedDescription }
            return nil
        }
    }

    private func listen() async throws -> AsyncStream<String> {
        try await engine.startLive(source: source(), vocabulary: Preferences.terms) { [weak self] level in
            Task { @MainActor in self?.level = level }
        }
    }

    private func source() -> AudioSource {
        guard let name = Preferences.store.string(forKey: Preferences.drawerTestAudio) else { return makeSource() }
        Diagnostics.log("using test audio \(name)")
        return FileSource(url: AppGroup.container.appending(path: name)) { @MainActor [weak self] in
            await self?.stop()
        }
    }
}
