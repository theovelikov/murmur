import AVFoundation
import CoreML
import os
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

enum SpeechEngineError: LocalizedError {
    case modelUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .modelUnavailable(let reason): "The speech model isn't ready: \(reason)"
        }
    }
}

struct LiveWords {
    private var inserted = 0
    private var previous: [String] = []

    mutating func update(_ text: String, final: Bool) -> String? {
        let words = text.split(separator: " ").map(String.init)
        let stable = final ? words.count : max(0, min(Self.agreement(previous, words), words.count - 1))
        previous = words
        guard stable > inserted else { return nil }
        let chunk = words[inserted..<stable].joined(separator: " ")
        inserted = stable
        return chunk + " "
    }

    private static func agreement(_ a: [String], _ b: [String]) -> Int {
        zip(a, b).prefix { normalized($0) == normalized($1) }.count
    }

    private static func normalized(_ word: String) -> String {
        word.lowercased().filter { $0.isLetter || $0.isNumber }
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

    @ObservationIgnored private let model: AsrModelVersion
    @ObservationIgnored private var recognizer: Task<AsrManager, Error>?
    @ObservationIgnored private var boosting: Task<VocabularyBoostingSession?, Never>?
    @ObservationIgnored private var boostedTerms: [String] = []
    @ObservationIgnored private var readyBooster: VocabularyBoostingSession?
    @ObservationIgnored private var boostingFinished = false
    @ObservationIgnored private var recording: Recording?

    nonisolated static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    private static let minimumSamples = 4_800
    private static let refreshSamples = 4_000

    private final class Recording {
        let samples = SampleBuffer()
        let reuse = BatchWindowReuseContext()
        let source: AudioSource
        var previews: Task<Void, Never>?
        var live: Task<Void, Never>?
        var finished = false

        init(source: AudioSource) {
            self.source = source
        }
    }

    enum VocabularyModel {
        case download
        case ifDownloaded
        case off
    }

    @ObservationIgnored private let vocabularyModel: VocabularyModel
    @ObservationIgnored private let computeUnits: MLComputeUnits
    @ObservationIgnored private let downloadsModel: Bool

    init(model: AsrModelVersion = .v2, vocabularyModel: VocabularyModel = .download, computeUnits: MLComputeUnits = .cpuAndNeuralEngine, downloadsModel: Bool = true) {
        self.model = model
        self.vocabularyModel = vocabularyModel
        self.computeUnits = computeUnits
        self.downloadsModel = downloadsModel
    }

    @concurrent nonisolated static func prefetch(_ model: AsrModelVersion) async {
        let folder = AppGroup.models.appending(path: "parakeet")
        let ctcHead = AppGroup.models.appending(path: Repo.parakeetCtc110m.folderName).appending(path: "CtcHead.mlmodelc")
        guard !AsrModels.modelsExist(at: folder, version: model) || !FileManager.default.fileExists(atPath: ctcHead.path) else { return }
        let started = ContinuousClock.now
        Diagnostics.log("fetching \(model) for the keyboard")
        do {
            _ = try await AsrModels.downloadAndLoad(to: folder, version: model)
            Diagnostics.log("fetched \(model) after \(ContinuousClock.now - started)")
        } catch {
            Diagnostics.log("fetching \(model) failed: \(Diagnostics.describe(error))")
        }
    }

    func warmUp(vocabulary: [String]) {
        if recognizer == nil || state.isFailed {
            recognizer = Task { try await loadRecognizer() }
        }
        if boosting == nil || boostedTerms != vocabulary || boostingFinished && readyBooster == nil {
            boostedTerms = vocabulary
            readyBooster = nil
            boostingFinished = false
            boosting = Task { [weak self, vocabularyModel, computeUnits] in
                let session = await Self.loadBoosting(vocabulary, model: vocabularyModel, computeUnits: computeUnits)
                if self?.boostedTerms == vocabulary {
                    self?.readyBooster = session
                    self?.boostingFinished = true
                }
                return session
            }
        }
    }

    func start(source: AudioSource, vocabulary: [String], previews showsPreviews: Bool = true, onLevel: @escaping LevelSink) throws -> AsyncStream<String> {
        warmUp(vocabulary: vocabulary)
        let recording = Recording(source: source)
        let samples = recording.samples
        let reuse = recording.reuse
        try source.start(format: Self.format, onBuffer: { samples.append($0) }, onLevel: onLevel)
        self.recording = recording
        let (previews, continuation) = AsyncStream<String>.makeStream(bufferingPolicy: .bufferingNewest(1))
        guard showsPreviews else {
            continuation.finish()
            return previews
        }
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

    func startLive(source: AudioSource, vocabulary: [String], onLevel: @escaping LevelSink) throws -> AsyncStream<String> {
        warmUp(vocabulary: vocabulary)
        let recording = Recording(source: source)
        let samples = recording.samples
        try source.start(format: Self.format, onBuffer: { samples.append($0) }, onLevel: onLevel)
        self.recording = recording
        let (chunks, continuation) = AsyncStream<String>.makeStream()
        let recognizer = recognizer
        recording.live = Task {
            defer { continuation.finish() }
            guard let manager = try? await recognizer?.value else { return }
            var detector = PauseDetector()
            var words = LiveWords()
            var phraseStart = 0
            var heard = 0
            while !Task.isCancelled {
                let finished = recording.finished
                let end = samples.count
                let cut = detector.nextCut(in: samples, after: phraseStart) ?? (finished ? end : nil)
                let phraseEnd = cut ?? end
                if phraseEnd - phraseStart >= Self.minimumSamples, cut != nil || phraseEnd - heard >= Self.refreshSamples {
                    heard = phraseEnd
                    if let text = try? await Self.recognize(samples.slice(phraseStart..<phraseEnd), with: manager, boosting: readyBooster),
                       !Task.isCancelled,
                       let chunk = words.update(text, final: cut != nil) {
                        Diagnostics.log("chunk at \(Double(phraseEnd) / 16_000)s: \(chunk.split(separator: " ").count) words")
                        continuation.yield(chunk)
                    }
                }
                if let cut {
                    phraseStart = cut
                    words = LiveWords()
                    if finished, cut >= end { return }
                    continue
                }
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        return chunks
    }

    func finishLive() async {
        guard let recording else { return }
        self.recording = nil
        recording.source.stop()
        recording.finished = true
        await recording.live?.value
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
        recording?.live?.cancel()
        recording = nil
    }

    private func loadRecognizer() async throws -> AsrManager {
        state = .loading
        let started = ContinuousClock.now
        Diagnostics.log("model \(model) on \(computeUnits.rawValue) load started, offline \(ModelHub.offlineMode), \(os_proc_available_memory() / 1_000_000) MB free")
        Self.removeStrayPartials(in: AppGroup.models)
        Self.removeOldModelCopy()
        Self.capCompiledModelCache()
        let folder = AppGroup.models.appending(path: "parakeet")
        let present = AsrModels.modelsExist(at: folder, version: model)
        guard present || downloadsModel else {
            let reason = "Open the Murmur app and keep it open until the speech model finishes downloading, then switch back to this keyboard."
            Diagnostics.log("model \(model) not downloaded yet, waiting for the app")
            state = .failed(reason)
            throw SpeechEngineError.modelUnavailable(reason)
        }
        do {
            let lastStep = Mutex(-1)
            let progress: ProgressHandler = { [weak self] progress in
                let downloading = if !present, case .downloading = progress.phase { true } else { false }
                let step = downloading ? Int(progress.fractionCompleted * 100) : 1_000
                let changed = lastStep.withLock { last in
                    defer { last = step }
                    return last != step
                }
                guard changed else { return }
                Task { @MainActor in
                    guard let self, self.state != .ready else { return }
                    if downloading {
                        if step % 10 == 0 { Diagnostics.log("model downloading \(step)%") }
                        self.state = .downloading(progress.fractionCompleted)
                    } else {
                        self.state = .loading
                    }
                }
            }
            let manager = try await Task.detached(priority: .userInitiated) { [model, computeUnits] in
                let configuration = AsrModels.defaultConfiguration()
                configuration.computeUnits = computeUnits
                let models = if present {
                    try await AsrModels.load(from: folder, configuration: configuration, version: model, progressHandler: progress)
                } else {
                    try await AsrModels.downloadAndLoad(to: folder, configuration: configuration, version: model, progressHandler: progress)
                }
                Diagnostics.log("model files loaded after \(ContinuousClock.now - started)")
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

    nonisolated static func capCompiledModelCache() {
        guard let bundle = Bundle.main.bundleIdentifier else { return }
        let cache = URL.cachesDirectory.appending(path: bundle).appending(path: "com.apple.e5rt.e5bundlecache")
        let size = Self.size(of: cache)
        guard size > 1_000_000_000 else { return }
        do {
            try FileManager.default.removeItem(at: cache)
            Diagnostics.log("cleared \(size / 1_000_000) MB of compiled model cache")
        } catch {
            Diagnostics.log("compiled model cache stays: \(Diagnostics.describe(error))")
        }
    }

    nonisolated private static func size(of folder: URL) -> Int {
        guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        var total = 0
        for case let file as URL in files {
            total += (try? file.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0
        }
        return total
    }

    nonisolated static func removeOldModelCopy() {
        let old = URL.applicationSupportDirectory.appending(path: "FluidAudio")
        guard FileManager.default.fileExists(atPath: old.path) else { return }
        do {
            try FileManager.default.removeItem(at: old)
            Diagnostics.log("removed old model copy")
        } catch {
            Diagnostics.log("old model copy stays: \(Diagnostics.describe(error))")
        }
    }

    nonisolated static func removeStrayPartials(in directory: URL) {
        guard let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else { return }
        for case let file as URL in files where file.pathExtension == "partial" {
            let finished = file.deletingPathExtension()
            guard FileManager.default.fileExists(atPath: finished.path) else { continue }
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: file.appendingPathExtension("etag"))
            Diagnostics.log("removed stray \(file.lastPathComponent) beside \(finished.lastPathComponent)")
        }
    }

    @concurrent nonisolated private static func loadBoosting(_ terms: [String], model: VocabularyModel, computeUnits: MLComputeUnits) async -> VocabularyBoostingSession? {
        guard !terms.isEmpty, model != .off else { return nil }
        let folder = AppGroup.models.appending(path: Repo.parakeetCtc110m.folderName)
        guard model == .download || CtcModels.modelsExist(at: folder) else {
            Diagnostics.log("vocabulary model not downloaded yet")
            return nil
        }
        let started = ContinuousClock.now
        do {
            let ctc = if computeUnits == .cpuOnly, CtcModels.modelsExist(at: folder) {
                try loadCtcOnCpu(from: folder)
            } else {
                try await CtcModels.downloadAndLoad(to: folder)
            }
            let vocabulary = CustomVocabularyContext(terms: terms.map { CustomVocabularyTerm(text: $0) })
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
        let result = try await transcribe(audio, with: manager, reuse: BatchWindowReuseContext())
        guard let boosting,
              let boosted = await boosting.rescore(text: result.text, tokenTimings: result.tokenTimings ?? [], audioSamples: audio)
        else { return result.text }
        return boosted.text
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
