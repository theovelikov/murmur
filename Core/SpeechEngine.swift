import AVFoundation
import CoreML
import os
import FluidAudio
import MurmurModels
import Observation
#if canImport(Speech)
import Speech
#endif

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
    @ObservationIgnored private var voicePrinter: Task<Void, Never>?
    @ObservationIgnored private var readyVoicePrinter: VoicePrinter?
    @ObservationIgnored private var recording: Recording?
    @ObservationIgnored private var appleLocale: Locale?
    @ObservationIgnored private var appleDownloading = false
    @ObservationIgnored private var appleUnavailable = false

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
        var finishHook: (@Sendable () async -> Void)?
        var cancelHook: (@Sendable () async -> Void)?

        init(source: AudioSource) {
            self.source = source
        }
    }

    init() {}

    func warmUp(vocabulary: [String]) {
        let backend = Preferences.speechBackend
        if backend != .parakeet, !appleUnavailable {
            Task { [weak self] in
                guard let self else { return }
                let ready = await self.checkAppleSpeech()
                if ready {
                    if self.state == .idle || self.state == .loading { self.state = .ready }
                } else {
                    self.warmUpParakeet(vocabulary: vocabulary)
                }
            }
            return
        }
        warmUpParakeet(vocabulary: vocabulary)
    }

    private func warmUpParakeet(vocabulary: [String]) {
        if recognizer == nil || state.isFailed {
            recognizer = Task { try await loadRecognizer() }
        }
        if voicePrinter == nil, Preferences.onlyMyVoice {
            let recognizer = recognizer
            voicePrinter = Task(priority: .utility) { [weak self] in
                _ = try? await recognizer?.value
                self?.readyVoicePrinter = await Self.loadVoicePrinter()
            }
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

    private func checkAppleSpeech() async -> Bool {
        #if canImport(Speech) && !targetEnvironment(simulator)
        if appleUnavailable { return false }
        if appleLocale != nil { return true }
        guard SpeechTranscriber.isAvailable else {
            Diagnostics.log("apple speech unavailable on this device")
            appleUnavailable = true
            return false
        }
        let requested = Locale.current
        var supported = await SpeechTranscriber.supportedLocale(equivalentTo: requested)
        if supported == nil {
            supported = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US"))
        }
        guard let locale = supported else {
            Diagnostics.log("apple speech has no supported locale for \(requested.identifier)")
            appleUnavailable = true
            return false
        }
        let probe = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        let status = await AssetInventory.status(forModules: [probe])
        Diagnostics.log("apple speech status: \(status) for \(locale.identifier)")
        if status == .installed {
            appleLocale = locale
            return true
        }
        if status == .supported, !appleDownloading {
            appleDownloading = true
            Task.detached(priority: .utility) { [weak self] in
                do {
                    _ = try? await AssetInventory.reserve(locale: locale)
                    if let request = try await AssetInventory.assetInstallationRequest(supporting: [probe]) {
                        try await request.downloadAndInstall()
                        Diagnostics.log("apple speech asset installed for \(locale.identifier)")
                        await MainActor.run {
                            self?.appleLocale = locale
                            self?.appleDownloading = false
                        }
                        return
                    }
                } catch {
                    Diagnostics.log("apple speech asset download failed: \(Diagnostics.describe(error))")
                }
                await MainActor.run { self?.appleDownloading = false }
            }
        }
        return false
        #else
        return false
        #endif
    }

    struct Pass: Sendable {
        let text: String
        let final: Bool
    }

    func startPhrases(source: AudioSource, vocabulary: [String], refreshSamples: Int, onLevel: @escaping LevelSink) async throws -> AsyncStream<Pass> {
        let backend = Preferences.speechBackend
        if backend != .parakeet, !appleUnavailable {
            if await checkAppleSpeech(), let locale = appleLocale {
                if let stream = try await startApplePhrases(locale: locale, source: source, vocabulary: vocabulary, onLevel: onLevel) {
                    return stream
                }
            }
        }
        return try await startParakeetPhrases(source: source, vocabulary: vocabulary, refreshSamples: refreshSamples, onLevel: onLevel)
    }

    private func startApplePhrases(locale: Locale, source: AudioSource, vocabulary: [String], onLevel: @escaping LevelSink) async throws -> AsyncStream<Pass>? {
        #if canImport(Speech) && !targetEnvironment(simulator)
        let recording = Recording(source: source)
        self.recording = recording
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        let targetFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber], considering: Self.format) ?? Self.format
        let converter: BufferConverter
        let analyzer = SpeechAnalyzer(modules: [transcriber], options: SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .lingering))
        let (inputs, inputContinuation) = AsyncStream<AnalyzerInput>.makeStream()
        do {
            converter = try BufferConverter(from: Self.format, to: targetFormat)
            let context = AnalysisContext()
            context.contextualStrings[.general] = vocabulary.map { TermCasing.parse($0).term }
            try await analyzer.setContext(context)
            try await analyzer.prepareToAnalyze(in: targetFormat)
            try await analyzer.start(inputSequence: inputs)
        } catch {
            Diagnostics.log("apple speech start failed, falling back to parakeet: \(Diagnostics.describe(error))")
            inputContinuation.finish()
            await analyzer.cancelAndFinishNow()
            appleUnavailable = true
            if self.recording === recording { self.recording = nil }
            return nil
        }

        do {
            try await source.start(format: Self.format, onBuffer: { buffer in
                if let converted = converter.convert(buffer) {
                    inputContinuation.yield(AnalyzerInput(buffer: converted))
                }
            }, onLevel: onLevel)
        } catch {
            inputContinuation.finish()
            await analyzer.cancelAndFinishNow()
            if self.recording === recording { self.recording = nil }
            throw error
        }

        guard self.recording === recording else {
            source.stop()
            inputContinuation.finish()
            await analyzer.cancelAndFinishNow()
            throw CancellationError()
        }

        state = .ready
        Diagnostics.log("engine active: apple speech (\(locale.identifier))")
        let (passes, continuation) = AsyncStream<Pass>.makeStream()
        let casing = TermCasing(vocabulary, brands: Preferences.brandTerms)
        let snippets = Snippets(Snippets.saved)
        let tidy = { (text: String) in snippets.apply(to: SpokenText.format(casing.apply(to: text))) }
        recording.finishHook = {
            inputContinuation.finish()
            try? await analyzer.finalizeAndFinishThroughEndOfInput()
        }
        recording.cancelHook = {
            inputContinuation.finish()
            await analyzer.cancelAndFinishNow()
        }
        recording.live = Task {
            defer { continuation.finish() }
            do {
                for try await result in transcriber.results {
                    if Task.isCancelled { return }
                    let raw = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    var formatted = tidy(raw)
                    if result.isFinal {
                        if recording.finished { formatted = SpokenText.ending(formatted) }
                        if !raw.isEmpty {
                            if Preferences.saveDiagnosticAudio {
                                Diagnostics.log("phrase [apple]: \(raw) -> \(formatted)")
                            } else {
                                Diagnostics.log("phrase [apple]: \(raw.split(separator: " ").count) words")
                            }
                        }
                        continuation.yield(Pass(text: formatted, final: true))
                    } else if !formatted.isEmpty {
                        continuation.yield(Pass(text: formatted, final: false))
                    }
                }
            } catch {
                if !Task.isCancelled {
                    Diagnostics.log("apple speech stream ended with error: \(Diagnostics.describe(error))")
                }
            }
        }
        return passes
        #else
        return nil
        #endif
    }

    private func startParakeetPhrases(source: AudioSource, vocabulary: [String], refreshSamples: Int, onLevel: @escaping LevelSink) async throws -> AsyncStream<Pass> {
        warmUpParakeet(vocabulary: vocabulary)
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
        Diagnostics.log("engine active: parakeet 110m")
        let (passes, continuation) = AsyncStream<Pass>.makeStream()
        let recognizer = recognizer
        let casing = TermCasing(vocabulary, brands: Preferences.brandTerms)
        let snippets = Snippets(Snippets.saved)
        let tidy = { (text: String) in snippets.apply(to: SpokenText.format(casing.apply(to: text))) }
        let profile = Preferences.onlyMyVoice && !(source is FileSource) ? VoiceProfile.load() : nil
        recording.live = Task {
            defer { continuation.finish() }
            guard let manager = try? await recognizer?.value else { return }
            var voices: VoiceGate?
            defer { voices?.profile.save() }
            var detector = PauseDetector()
            var gate = ForegroundGate()
            var phraseStart = 0
            var heard = 0
            var livePasses = 0
            while !Task.isCancelled {
                if voices == nil, let profile, let printer = readyVoicePrinter {
                    voices = VoiceGate(printer: printer, profile: profile)
                }
                let finished = recording.finished
                let end = samples.count
                if let cut = detector.nextCut(in: samples, after: phraseStart) ?? (finished ? end : nil) {
                    var text = ""
                    let phrase = samples.slice(phraseStart..<cut)
                    var audio = phrase
                    if cut - phraseStart >= (finished ? Self.minimumSamples / 3 : Self.minimumSamples), let needed = gate.confidenceNeeded(for: audio) {
                        if finished, cut - detector.lastSpeech <= 2 * PauseDetector.window {
                            audio += repeatElement(0, count: Self.closingSilence)
                        }
                        if audio.count < Self.shortestClip {
                            audio += repeatElement(0, count: Self.shortestClip - audio.count)
                        }
                        if let recognized = try? await Self.recognize(audio, with: manager, boosting: readyBooster) {
                            var kept = recognized.confidence >= needed ? recognized.text : ""
                            if !kept.isEmpty, await voices?.keeps(phrase) == false { kept = "" }
                            text = tidy(kept)
                            if finished, cut >= end { text = SpokenText.ending(text) }
                            if !recognized.text.isEmpty {
                                if Preferences.saveDiagnosticAudio {
                                    Diagnostics.log("phrase [parakeet \(String(format: "%.2f", recognized.confidence))/\(String(format: "%.2f", needed))]: \(recognized.text) -> \(text)")
                                } else {
                                    Diagnostics.log("phrase [parakeet \(String(format: "%.2f", recognized.confidence))/\(String(format: "%.2f", needed))]: \(recognized.text.split(separator: " ").count) words")
                                }
                            }
                        }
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
                    if let needed = gate.confidenceNeeded(for: audio), let recognized = try? await Self.recognize(audio, with: manager, boosting: nil),
                       recognized.confidence >= needed, !Task.isCancelled {
                        let tidied = tidy(recognized.text)
                        let owners = tidied.isEmpty ? true : await voices?.mayShow(audio) ?? true
                        if owners {
                            if !tidied.isEmpty { livePasses += 1 }
                            continuation.yield(Pass(text: tidied, final: false))
                        }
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
        if let finishHook = recording.finishHook {
            await finishHook()
        }
        await recording.live?.value
    }

    func cancel() {
        guard let recording else { return }
        self.recording = nil
        recording.source.stop()
        recording.live?.cancel()
        if let cancelHook = recording.cancelHook {
            Task { await cancelHook() }
        }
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

    @concurrent nonisolated private static func loadVoicePrinter() async -> VoicePrinter? {
        let started = ContinuousClock.now
        do {
            let printer = try VoicePrinter.load(from: BundledModels.voice)
            Diagnostics.log("voice check ready after \(ContinuousClock.now - started)")
            return printer
        } catch {
            Diagnostics.log("voice check failed: \(Diagnostics.describe(error))")
            return nil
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
