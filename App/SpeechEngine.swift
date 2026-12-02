import AVFoundation
import FluidAudio
import Observation
import Synchronization

final class SampleBuffer: Sendable {
    private let samples = Mutex<[Float]>([])

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData?[0] else { return }
        let chunk = UnsafeBufferPointer(start: data, count: Int(buffer.frameLength))
        samples.withLock { $0.append(contentsOf: chunk) }
    }

    func snapshot() -> [Float] {
        samples.withLock { $0 }
    }
}

enum SpeechEngineError: LocalizedError {
    case modelUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .modelUnavailable(let reason): "The speech model isn't ready: \(reason)"
        }
    }
}

@MainActor
@Observable
final class SpeechEngine {
    enum ModelState: Equatable {
        case idle
        case downloading(Double)
        case loading
        case ready
        case failed(String)
    }

    private(set) var state: ModelState = .idle

    @ObservationIgnored private var recognizer: Task<AsrManager, Error>?
    @ObservationIgnored private var boosting: Task<VocabularyBoostingSession?, Never>?
    @ObservationIgnored private var boostedTerms: [String] = []
    @ObservationIgnored private var recording: Recording?

    static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private static let minimumSamples = 4_800

    private final class Recording {
        let samples = SampleBuffer()
        let reuse = BatchWindowReuseContext()
        let source: AudioSource
        var previews: Task<Void, Never>?

        init(source: AudioSource) {
            self.source = source
        }
    }

    func warmUp(vocabulary: [String]) {
        if recognizer == nil || state.isFailed {
            recognizer = Task { try await loadRecognizer() }
        }
        if boosting == nil || boostedTerms != vocabulary {
            boostedTerms = vocabulary
            boosting = Task { await Self.loadBoosting(vocabulary) }
        }
    }

    func start(source: AudioSource, vocabulary: [String], onLevel: @escaping LevelSink) throws -> AsyncStream<String> {
        warmUp(vocabulary: vocabulary)
        let recording = Recording(source: source)
        let samples = recording.samples
        let reuse = recording.reuse
        try source.start(format: Self.format, onBuffer: { samples.append($0) }, onLevel: onLevel)
        self.recording = recording
        let (previews, continuation) = AsyncStream<String>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let recognizer = recognizer
        recording.previews = Task {
            defer { continuation.finish() }
            guard let manager = try? await recognizer?.value else { return }
            var transcribed = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(700))
                let audio = samples.snapshot()
                guard audio.count >= Self.minimumSamples, audio.count > transcribed, !Task.isCancelled else { continue }
                transcribed = audio.count
                if let result = try? await Self.transcribe(audio, with: manager, reuse: reuse), !Task.isCancelled {
                    continuation.yield(result.text)
                }
            }
        }
        return previews
    }

    func stop() async throws -> String {
        guard let recording else { return "" }
        self.recording = nil
        recording.source.stop()
        recording.previews?.cancel()
        let audio = recording.samples.snapshot()
        guard audio.count >= Self.minimumSamples else { return "" }
        guard let recognizer else { throw SpeechEngineError.modelUnavailable("not loaded") }
        let manager: AsrManager
        do {
            manager = try await recognizer.value
        } catch {
            throw SpeechEngineError.modelUnavailable(error.localizedDescription)
        }
        let result = try await Self.transcribe(audio, with: manager, reuse: recording.reuse)
        guard let session = await boosting?.value,
              let boosted = await session.rescore(text: result.text, tokenTimings: result.tokenTimings ?? [], audioSamples: audio)
        else { return result.text }
        return boosted.text
    }

    func cancel() {
        recording?.source.stop()
        recording?.previews?.cancel()
        recording = nil
    }

    private func loadRecognizer() async throws -> AsrManager {
        state = .loading
        do {
            let models = try await AsrModels.downloadAndLoad(version: .v2) { [weak self] progress in
                Task { @MainActor in
                    guard let self, self.state != .ready else { return }
                    if case .downloading = progress.phase {
                        self.state = .downloading(progress.fractionCompleted)
                    } else {
                        self.state = .loading
                    }
                }
            }
            let manager = AsrManager(config: .default)
            try await manager.loadModels(models)
            state = .ready
            return manager
        } catch {
            state = .failed(error.localizedDescription)
            throw error
        }
    }

    private static func loadBoosting(_ terms: [String]) async -> VocabularyBoostingSession? {
        guard !terms.isEmpty else { return nil }
        do {
            let ctc = try await CtcModels.downloadAndLoad()
            let vocabulary = CustomVocabularyContext(terms: terms.map { CustomVocabularyTerm(text: $0) })
            return try await VocabularyBoostingSession(vocabulary: vocabulary, ctcModels: ctc)
        } catch {
            return nil
        }
    }

    private static func transcribe(_ audio: [Float], with manager: AsrManager, reuse: BatchWindowReuseContext) async throws -> ASRResult {
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        return try await manager.transcribe(audio, decoderState: &state, reuse: reuse)
    }
}

private extension SpeechEngine.ModelState {
    var isFailed: Bool {
        if case .failed = self { true } else { false }
    }
}
