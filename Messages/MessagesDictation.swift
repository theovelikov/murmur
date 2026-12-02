import AVFoundation
import Observation

@MainActor
@Observable
final class MessagesDictation {
    enum Phase {
        case idle
        case listening
        case finishing
    }

    private(set) var phase: Phase = .idle
    private(set) var level: Float = 0
    private(set) var errorMessage: String?
    private(set) var transcript = ""

    @ObservationIgnored var insert: (String) -> Void = { _ in }
    @ObservationIgnored private let engine = SpeechEngine(model: .tdtCtc110m, downloadsVocabularyModel: false)
    @ObservationIgnored private var writer: Task<Void, Never>?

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
        guard phase == .idle else { return }
        errorMessage = nil
        transcript = ""
        if AVAudioApplication.shared.recordPermission == .undetermined {
            _ = await AVAudioApplication.requestRecordPermission()
        }
        Diagnostics.log("start: model \(engine.state)")
        phase = .listening
        guard let chunks = await listenWithRetries() else {
            phase = .idle
            return
        }
        writer = Task { [weak self] in
            for await chunk in chunks {
                guard let self else { return }
                let words = chunk.trimmingCharacters(in: .whitespaces)
                transcript = transcript.isEmpty ? words : transcript + " " + words
            }
        }
    }

    func stop() async {
        guard phase == .listening else { return }
        phase = .finishing
        level = 0
        await engine.finishLive()
        await writer?.value
        writer = nil
        if !transcript.isEmpty {
            insert(transcript)
            Diagnostics.log("inserted \(transcript.split(separator: " ").count) words")
        }
        transcript = ""
        phase = .idle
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
            let chunks = try await MicRelease.start(releasing: .app, while: { phase == .listening }) { try listen() }
            Diagnostics.log("listening")
            return chunks
        } catch {
            if phase == .listening { errorMessage = error.localizedDescription }
            return nil
        }
    }

    private func listen() throws -> AsyncStream<String> {
        try engine.startLive(source: source(), vocabulary: Preferences.terms) { [weak self] level in
            Task { @MainActor in self?.level = level }
        }
    }

    private func source() -> AudioSource {
        guard let name = Preferences.store.string(forKey: Preferences.drawerTestAudio) else { return MicrophoneSource() }
        Diagnostics.log("using test audio \(name)")
        return FileSource(url: AppGroup.container.appending(path: name)) { @MainActor [weak self] in
            await self?.stop()
        }
    }
}
