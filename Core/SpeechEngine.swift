import AVFoundation
import CoreML
import os
import FluidAudio
import MurmurModels
import Observation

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
    @ObservationIgnored private var boosting: Task<Booster?, Never>?
    @ObservationIgnored private var boostedTerms: [String] = []
    @ObservationIgnored private var readyBooster: Booster?
    @ObservationIgnored private var recording: Recording?

    nonisolated static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private static let minimumSamples = 4_800
    private static let closingSilence = 6_400
    private static let shortestClip = 20_000

    struct Booster: Sendable {
        let session: VocabularyBoostingSession
        let spotter: CtcKeywordSpotter
        let vocabulary: [Int: String]
    }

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
        let tidy = { (text: String) in SpokenText.format(casing.apply(to: text)) }
        recording.live = Task {
            defer { continuation.finish() }
            guard let manager = try? await recognizer?.value else { return }
            var detector = PauseDetector()
            var gate = ForegroundGate()
            var phraseStart = 0
            var heard = 0
            var livePasses = 0
            while !Task.isCancelled {
                let finished = recording.finished
                let end = samples.count
                if let cut = detector.nextCut(in: samples, after: phraseStart) ?? (finished ? end : nil) {
                    var text = ""
                    var audio = samples.slice(phraseStart..<cut)
                    if cut - phraseStart >= (finished ? Self.minimumSamples / 3 : Self.minimumSamples), let needed = gate.confidenceNeeded(for: audio) {
                        if finished, cut - detector.lastSpeech <= 2 * PauseDetector.window {
                            audio += repeatElement(0, count: Self.closingSilence)
                        }
                        if audio.count < Self.shortestClip {
                            audio += repeatElement(0, count: Self.shortestClip - audio.count)
                        }
                        let heard = try? await Self.recognize(audio, with: manager, boosting: readyBooster)
                        text = tidy(heard.map { $0.confidence >= needed ? $0.text : "" } ?? "")
                        if finished, cut >= end { text = SpokenText.ending(text) }
                    }
                    if Task.isCancelled { return }
                    continuation.yield(Pass(text: text, final: true))
                    phraseStart = cut
                    heard = cut
                    livePasses = 0
                    if finished, cut >= end { return }
                    continue
                }
                if end - phraseStart >= Self.minimumSamples, end - heard >= (livePasses >= 2 ? refreshSamples : refreshSamples / 2), detector.lastSpeech > heard {
                    heard = end
                    let audio = samples.slice(phraseStart..<end)
                    if let needed = gate.confidenceNeeded(for: audio), let heard = try? await Self.recognize(audio, with: manager, boosting: nil),
                       heard.confidence >= needed, !Task.isCancelled {
                        let tidied = tidy(heard.text)
                        if !tidied.isEmpty { livePasses += 1 }
                        continuation.yield(Pass(text: tidied, final: false))
                    }
                }
                if recording.finished { continue }
                try? await Task.sleep(for: .milliseconds(25))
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

    @concurrent nonisolated private static func loadBoosting(_ terms: [String]) async -> Booster? {
        guard !terms.isEmpty else { return nil }
        let started = ContinuousClock.now
        do {
            let ctc = try loadCtcOnCpu(from: BundledModels.vocabulary)
            let vocabulary = CustomVocabularyContext(terms: terms.map(TermCasing.parse).map { CustomVocabularyTerm(text: $0.term, aliases: $0.aliases.isEmpty ? nil : $0.aliases) }, minSimilarity: 0.7)
            let session = try await VocabularyBoostingSession(vocabulary: vocabulary, ctcModels: ctc, thresholds: .init(cbw: 1))
            Diagnostics.log("vocabulary ready after \(ContinuousClock.now - started)")
            return Booster(session: session, spotter: CtcKeywordSpotter(models: ctc), vocabulary: ctc.vocabulary)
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

    private static func recognize(_ audio: [Float], with manager: AsrManager, boosting: Booster?) async throws -> (text: String, confidence: Float) {
        let audio = ForegroundGate.boosted(audio)
        var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
        let result = try await manager.transcribe(audio, decoderState: &state)
        guard let boosting else { return (result.text, result.confidence) }
        let text = await boosting.session.rescore(text: result.text, tokenTimings: result.tokenTimings ?? [], audioSamples: audio)?.text ?? result.text
        guard DigitRepair.needed(text), let timings = result.tokenTimings,
              let spot = try? await boosting.spotter.spotKeywordsWithLogProbs(audioSamples: audio, customVocabulary: CustomVocabularyContext(terms: []))
        else { return (text, result.confidence) }
        let heard = DigitRepair.ctcWords(logProbs: spot.logProbs, frameDuration: spot.frameDuration, vocabulary: boosting.vocabulary, blank: boosting.spotter.blankId)
        return (DigitRepair.repair(text, words: DigitRepair.words(fromPieces: timings.map { ($0.token, $0.startTime, $0.endTime) }), heard: heard), result.confidence)
    }
}

private extension SpeechEngine.ModelState {
    var isFailed: Bool {
        if case .failed = self { true } else { false }
    }
}
