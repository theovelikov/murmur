import AVFoundation
import CoreML
import os
import FluidAudio
import MurmurModels
import Observation
import Synchronization

final class SampleBuffer: Sendable {
    private let samples = Mutex<[Float]>([])

    func append(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData?[0] else { return }
        let chunk = UnsafeBufferPointer(start: data, count: Int(buffer.frameLength))
        samples.withLock { $0.append(contentsOf: chunk) }
    }

    var count: Int {
        samples.withLock { $0.count }
    }

    func slice(_ range: Range<Int>) -> [Float] {
        samples.withLock { Array($0[range]) }
    }
}

struct PauseDetector {
    static let window = 1_600
    private static let pauseWindows = 6
    private static let floorWindows = 50
    private static let longestPhrase = 16_000 * 25

    private var scanned = 0
    private(set) var lastSpeech = 0
    private var recent: [Float] = []
    private var heardSpeech = false
    private var quietWindows = 0

    mutating func nextCut(in samples: SampleBuffer, after committed: Int) -> Int? {
        let end = samples.count
        while scanned + Self.window <= end {
            let level = Self.rms(samples.slice(scanned..<scanned + Self.window))
            scanned += Self.window
            recent.append(level)
            if recent.count > Self.floorWindows { recent.removeFirst() }
            let floor = recent.min() ?? level
            if level > max(floor * 3, 0.003) {
                heardSpeech = true
                quietWindows = 0
                lastSpeech = scanned
            } else {
                quietWindows += 1
            }
            if heardSpeech && quietWindows >= Self.pauseWindows || scanned - committed >= Self.longestPhrase {
                heardSpeech = false
                quietWindows = 0
                return scanned
            }
        }
        return nil
    }

    private static func rms(_ audio: [Float]) -> Float {
        (audio.reduce(0) { $0 + $1 * $1 } / Float(audio.count)).squareRoot()
    }
}

struct TermCasing: Sendable {
    private let fixes: [(pattern: NSRegularExpression, term: String)]

    init(_ terms: [String]) {
        fixes = terms
            .filter { $0.dropFirst().contains(where: \.isUppercase) }
            .compactMap { term in
                let pattern = "(?<![\\w.])" + NSRegularExpression.escapedPattern(for: term) + "(?![\\w])"
                return (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)).map { ($0, term) }
            }
    }

    func apply(to text: String) -> String {
        fixes.reduce(text) { text, fix in
            fix.pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: NSRegularExpression.escapedTemplate(for: fix.term))
        }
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
        case loading
        case ready
        case failed(String)
    }

    private(set) var state: ModelState = .idle

    @ObservationIgnored private var recognizer: Task<AsrManager, Error>?
    @ObservationIgnored private var boosting: Task<VocabularyBoostingSession?, Never>?
    @ObservationIgnored private var boostedTerms: [String] = []
    @ObservationIgnored private var readyBooster: VocabularyBoostingSession?
    @ObservationIgnored private var recording: Recording?

    nonisolated static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private static let minimumSamples = 4_800
    private static let closingSilence = 6_400
    private static let shortestClip = 20_000

    private final class Recording {
        let samples = SampleBuffer()
        let source: AudioSource
        var live: Task<Void, Never>?
        var finished = false

        init(source: AudioSource) {
            self.source = source
        }
    }

    init() {}

    func warmUp(vocabulary: [String]) {
        if recognizer == nil || state.isFailed {
            recognizer = Task { try await loadRecognizer() }
        }
        if boosting == nil || boostedTerms != vocabulary {
            boostedTerms = vocabulary
            readyBooster = nil
            let recognizer = recognizer
            boosting = Task { [weak self] in
                _ = try? await recognizer?.value
                let session = await Self.loadBoosting(vocabulary)
                if self?.boostedTerms == vocabulary { self?.readyBooster = session }
                return session
            }
        }
    }

    struct Pass: Sendable {
        let text: String
        let final: Bool
    }

    func startPhrases(source: AudioSource, vocabulary: [String], refreshSamples: Int, onLevel: @escaping LevelSink) async throws -> AsyncStream<Pass> {
        warmUp(vocabulary: vocabulary)
        let recording = Recording(source: source)
        let samples = recording.samples
        self.recording = recording
        do {
            try await source.start(format: Self.format, onBuffer: { samples.append($0) }, onLevel: onLevel)
        } catch {
            if self.recording === recording { self.recording = nil }
            throw error
        }
        guard self.recording === recording else {
            source.stop()
            throw CancellationError()
        }
        let (passes, continuation) = AsyncStream<Pass>.makeStream()
        let recognizer = recognizer
        let casing = TermCasing(vocabulary)
        recording.live = Task {
            defer { continuation.finish() }
            guard let manager = try? await recognizer?.value else { return }
            var detector = PauseDetector()
            var phraseStart = 0
            var heard = 0
            while !Task.isCancelled {
                let finished = recording.finished
                let end = samples.count
                if let cut = detector.nextCut(in: samples, after: phraseStart) ?? (finished ? end : nil) {
                    var text = ""
                    if cut - phraseStart >= (finished ? Self.minimumSamples / 3 : Self.minimumSamples) {
                        var audio = samples.slice(phraseStart..<cut)
                        if finished, cut - detector.lastSpeech <= 2 * PauseDetector.window {
                            audio += repeatElement(0, count: Self.closingSilence)
                        }
                        if audio.count < Self.shortestClip {
                            audio += repeatElement(0, count: Self.shortestClip - audio.count)
                        }
                        text = casing.apply(to: (try? await Self.recognize(audio, with: manager, boosting: readyBooster)) ?? "")
                    }
                    if Task.isCancelled { return }
                    continuation.yield(Pass(text: text, final: true))
                    phraseStart = cut
                    heard = cut
                    if finished, cut >= end { return }
                    continue
                }
                if end - phraseStart >= Self.minimumSamples, end - heard >= refreshSamples, detector.lastSpeech > heard {
                    heard = end
                    if let text = try? await Self.recognize(samples.slice(phraseStart..<end), with: manager, boosting: nil),
                       !Task.isCancelled {
                        continuation.yield(Pass(text: casing.apply(to: text), final: false))
                    }
                }
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        return passes
    }

    func finishLive() async {
        guard let recording else { return }
        self.recording = nil
        await recording.source.finish()
        recording.finished = true
        await recording.live?.value
    }

    func cancel() {
        recording?.source.stop()
        recording?.live?.cancel()
        recording = nil
    }

    private func loadRecognizer() async throws -> AsrManager {
        state = .loading
        let started = ContinuousClock.now
        Diagnostics.log("model load started, \(os_proc_available_memory() / 1_000_000) MB free")
        do {
            let manager = try await Task.detached(priority: .userInitiated) {
                let configuration = AsrModels.defaultConfiguration()
                configuration.computeUnits = .cpuOnly
                let models = try AsrModels.loadLocal(from: BundledModels.transcriber, version: .tdtCtc110m, configuration: configuration)
                let manager = AsrManager(config: .default)
                try await manager.loadModels(models)
                return manager
            }.value
            state = .ready
            Diagnostics.log("model ready after \(ContinuousClock.now - started), \(os_proc_available_memory() / 1_000_000) MB left")
            return manager
        } catch {
            Diagnostics.log("model failed after \(ContinuousClock.now - started): \(Diagnostics.describe(error))")
            state = .failed(error.localizedDescription)
            throw error
        }
    }

    @concurrent nonisolated private static func loadBoosting(_ terms: [String]) async -> VocabularyBoostingSession? {
        guard !terms.isEmpty else { return nil }
        let started = ContinuousClock.now
        do {
            let ctc = try loadCtcOnCpu(from: BundledModels.vocabulary)
            let vocabulary = CustomVocabularyContext(terms: terms.map { CustomVocabularyTerm(text: $0) }, minSimilarity: 0.7)
            let session = try await VocabularyBoostingSession(vocabulary: vocabulary, ctcModels: ctc)
            Diagnostics.log("vocabulary ready after \(ContinuousClock.now - started)")
            return session
        } catch {
            Diagnostics.log("vocabulary failed: \(Diagnostics.describe(error))")
            return nil
        }
    }

    nonisolated private static func loadCtcOnCpu(from folder: URL) throws -> CtcModels {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        let tokens = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appending(path: "vocab.json"))) as? [String: String] ?? [:]
        return CtcModels(
            melSpectrogram: try MLModel(contentsOf: folder.appending(path: "MelSpectrogram.mlmodelc"), configuration: configuration),
            encoder: try MLModel(contentsOf: folder.appending(path: "AudioEncoder.mlmodelc"), configuration: configuration),
            configuration: configuration,
            vocabulary: Dictionary(uniqueKeysWithValues: tokens.compactMap { key, value in Int(key).map { ($0, value) } }),
            directory: folder
        )
    }

    private static func recognize(_ audio: [Float], with manager: AsrManager, boosting: VocabularyBoostingSession?) async throws -> String {
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let result = try await manager.transcribe(audio, decoderState: &state)
        guard let boosting,
              let boosted = await boosting.rescore(text: result.text, tokenTimings: result.tokenTimings ?? [], audioSamples: audio)
        else { return result.text }
        return boosted.text
    }
}

private extension SpeechEngine.ModelState {
    var isFailed: Bool {
        if case .failed = self { true } else { false }
    }
}
