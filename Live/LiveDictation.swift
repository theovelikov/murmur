import AVFoundation
import Observation

@MainActor
@Observable
final class LiveDictation {
    enum Phase {
        case idle
        case starting
        case listening
        case finishing
    }

    enum Delivery {
        case whenFinished
        case asSpoken
    }

    private(set) var phase: Phase = .idle
    private(set) var level: Float = 0
    private(set) var isPolishing = false
    private(set) var errorMessage: String?
    private(set) var transcript = ""
    private(set) var listeningSince = Date.now

    @ObservationIgnored var insert: (String) -> Void = { _ in }
    @ObservationIgnored var typePhrase: (_ text: String, _ final: Bool) -> Void = { _, _ in }
    @ObservationIgnored var startTyping: () -> Void = {}
    @ObservationIgnored var cancelTyping: () -> Void = {}
    @ObservationIgnored var recordedForPolish: () -> (text: String, context: String) = { ("", "") }
    @ObservationIgnored var applyPolish: (String) -> Bool = { _ in false }
    @ObservationIgnored private let delivery: Delivery
    @ObservationIgnored private let refreshSamples: Int
    @ObservationIgnored private let makeSource: () -> AudioSource
    @ObservationIgnored private let engine: SpeechEngine
    @ObservationIgnored private let polisher = Polisher()
    @ObservationIgnored private var committed: [String] = []
    @ObservationIgnored private var writer: Task<Void, Never>?
    @ObservationIgnored private var finishing: Task<Void, Never>?
    @ObservationIgnored private var polishTask: Task<Void, Never>?

    init(delivery: Delivery, refreshSamples: Int, engine: SpeechEngine, source makeSource: @escaping () -> AudioSource) {
        self.delivery = delivery
        self.refreshSamples = refreshSamples
        self.engine = engine
        self.makeSource = makeSource
    }

    var modelState: SpeechEngine.ModelState { engine.state }
    var isActive: Bool { phase == .starting || phase == .listening }

    func warmUp() {
        engine.warmUp(vocabulary: Preferences.terms)
    }

    func toggle() async {
        if isActive {
            await stop()
        } else {
            await start()
        }
    }

    func start() async {
        cancelPolish()
        await finishing?.value
        guard phase == .idle else { return }
        errorMessage = nil
        transcript = ""
        committed = []
        startTyping()
        Diagnostics.log("start: model \(engine.state)")
        phase = .starting
        MicRelease.request(.app)
        let started = ContinuousClock.now
        guard let passes = await listenWithRetries() else {
            if phase == .starting { phase = .idle }
            return
        }
        Diagnostics.log("listening after \(Int((ContinuousClock.now - started) / .milliseconds(1))) ms")
        listeningSince = .now
        phase = .listening
        let typePhrase = typePhrase
        writer = Task { [weak self] in
            for await pass in passes {
                self?.show(pass, typing: typePhrase)
            }
        }
    }

    func stop() async {
        if phase == .starting {
            cancel()
            if errorMessage == nil { errorMessage = "The mic wasn't ready yet. Tap to try again." }
            return
        }
        guard phase == .listening else { return }
        phase = .finishing
        level = 0
        let work = Task { await finish() }
        finishing = work
        await work.value
        finishing = nil
    }

    private func show(_ pass: SpeechEngine.Pass, typing typePhrase: (String, Bool) -> Void) {
        let text = pass.text.trimmingCharacters(in: .whitespaces)
        let phrases = text.isEmpty ? committed : committed + [text]
        if pass.final { committed = phrases }
        transcript = phrases.joined(separator: " ")
        if delivery == .asSpoken { typePhrase(text, pass.final) }
    }

    private func finish() async {
        await engine.finishLive()
        await writer?.value
        writer = nil
        let text = committed.joined(separator: " ")
        if delivery == .whenFinished, !text.isEmpty {
            insert(text)
        }
        Diagnostics.log("finished with \(text.split(separator: " ").count) words")
        if text.isEmpty, errorMessage == nil { errorMessage = "Didn't catch that. Tap to try again." }
        transcript = ""
        phase = .idle
        if delivery == .asSpoken, !text.isEmpty {
            startPolish()
        }
    }

    func cancelPolish() {
        polishTask?.cancel()
        polishTask = nil
        isPolishing = false
    }

    private func startPolish() {
        let mode = Preferences.polishMode
        guard mode != .off else { return }
        let snapshot = recordedForPolish()
        let raw = snapshot.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Cleanup.words(raw).count >= 2 else { return }
        cancelPolish()
        isPolishing = true
        let vocabulary = Preferences.terms
        let apiKey = Keychain.apiKey
        let polisher = polisher
        let started = ContinuousClock.now
        polishTask = Task { [weak self] in
            let result = await polisher.clean(raw, vocabulary: vocabulary, apiKey: apiKey, mode: mode, contextBefore: snapshot.context)
            guard !Task.isCancelled, let self else { return }
            self.isPolishing = false
            self.polishTask = nil
            guard let result else { return }
            let elapsed = Int((ContinuousClock.now - started) / .milliseconds(1))
            if result.text != raw {
                let applied = self.applyPolish(result.text)
                Diagnostics.log("polish [\(result.source) \(elapsed) ms, applied=\(applied)]: \(raw) -> \(result.text)")
            } else {
                Diagnostics.log("polish [\(result.source) \(elapsed) ms]: unchanged")
            }
        }
    }

    func report(_ message: String) {
        errorMessage = message
    }

    func fail(_ message: String) async {
        guard isActive else { return }
        errorMessage = message
        await stop()
    }

    func cancel() {
        cancelPolish()
        engine.cancel()
        writer?.cancel()
        writer = nil
        cancelTyping()
        transcript = ""
        committed = []
        level = 0
        phase = .idle
    }

    private func listenWithRetries() async -> AsyncStream<SpeechEngine.Pass>? {
        do {
            return try await MicRelease.start(releasing: .app, while: { phase == .starting }) { try await listen() }
        } catch {
            if phase == .starting { errorMessage = error.localizedDescription }
            return nil
        }
    }

    private func listen() async throws -> AsyncStream<SpeechEngine.Pass> {
        try await engine.startPhrases(source: source(), vocabulary: Preferences.terms, refreshSamples: refreshSamples) { [weak self] level in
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
