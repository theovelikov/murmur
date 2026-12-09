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
    @ObservationIgnored var unpolishedForPolish: () -> (raw: String, context: String) = { ("", "") }
    @ObservationIgnored var applySegmentPolish: (_ rawSegment: String, _ polished: String) -> Bool = { _, _ in false }
    @ObservationIgnored var writingContext: () -> WritingContext = { .general }
    @ObservationIgnored private let delivery: Delivery
    @ObservationIgnored private let refreshSamples: Int
    @ObservationIgnored private let makeSource: () -> AudioSource
    @ObservationIgnored private let engine: SpeechEngine
    @ObservationIgnored private let polisher: Polisher
    @ObservationIgnored private var committed: [String] = []
    @ObservationIgnored private var writer: Task<Void, Never>?
    @ObservationIgnored private var finishing: Task<Void, Never>?
    @ObservationIgnored private var polishTask: Task<Void, Never>?
    @ObservationIgnored private var speculativeTask: Task<Void, Never>?
    @ObservationIgnored private var cachedSegments: [(raw: String, polished: String)] = []
    @ObservationIgnored private var failedSpeculative: String?

    init(delivery: Delivery, refreshSamples: Int, engine: SpeechEngine, polisher: Polisher = Polisher(), source makeSource: @escaping () -> AudioSource) {
        self.delivery = delivery
        self.refreshSamples = refreshSamples
        self.engine = engine
        self.polisher = polisher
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
        if delivery == .asSpoken {
            typePhrase(text, pass.final)
            if pass.final, !text.isEmpty {
                maybeStartSpeculativePolish()
            }
        }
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
        speculativeTask?.cancel()
        speculativeTask = nil
        cachedSegments = []
        failedSpeculative = nil
        isPolishing = false
    }

    private func maybeStartSpeculativePolish() {
        guard phase == .listening, speculativeTask == nil else { return }
        let mode = Preferences.polishMode
        guard mode != .off else { return }
        let snapshot = unpolishedForPolish()
        let (stitchedPrefix, remaining) = Self.consumeCached(from: snapshot.raw, segments: cachedSegments)
        guard Cleanup.words(remaining).count >= 6,
              let last = remaining.last, ".!?".contains(last),
              remaining != failedSpeculative
        else { return }
        let context = String((snapshot.context + (stitchedPrefix.isEmpty ? "" : " " + stitchedPrefix)).suffix(200))
        let vocabulary = Preferences.terms
        let apiKey = Keychain.apiKey
        let polisher = polisher
        let writing = writingContext()
        let started = ContinuousClock.now
        speculativeTask = Task { [weak self] in
            let result = await polisher.clean(remaining, vocabulary: vocabulary, apiKey: apiKey, mode: mode, contextBefore: context, context: writing, timeout: 4)
            guard !Task.isCancelled, let self else { return }
            self.speculativeTask = nil
            if result == nil { self.failedSpeculative = remaining }
            if let result {
                let elapsed = Int((ContinuousClock.now - started) / .milliseconds(1))
                if stitchedPrefix.isEmpty, self.applySegmentPolish(remaining, result.text) {
                    if Preferences.saveDiagnosticAudio {
                        Diagnostics.log("polish-live [\(result.source) \(elapsed) ms]: \(result.text == remaining ? "unchanged" : "\(remaining) -> \(result.text)")")
                    } else {
                        Diagnostics.log("polish-live [\(result.source) \(elapsed) ms]: \(result.text == remaining ? "unchanged" : "updated")")
                    }
                } else {
                    self.cachedSegments.append((raw: remaining, polished: result.text))
                    Diagnostics.log("polish-cached [\(result.source) \(elapsed) ms]: \(remaining.count) chars")
                }
            }
            if self.phase == .listening {
                self.maybeStartSpeculativePolish()
            }
        }
    }

    private func startPolish() {
        let mode = Preferences.polishMode
        guard mode != .off else { return }
        let pendingSpeculative = speculativeTask
        polishTask?.cancel()
        isPolishing = true
        let vocabulary = Preferences.terms
        let apiKey = Keychain.apiKey
        let polisher = polisher
        let writing = writingContext()
        let started = ContinuousClock.now
        polishTask = Task { [weak self] in
            if let pendingSpeculative {
                await pendingSpeculative.value
            }
            guard !Task.isCancelled, let self else { return }
            let unpolished = self.unpolishedForPolish()
            let rawSegment = unpolished.raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if rawSegment.isEmpty {
                self.cachedSegments = []
                self.isPolishing = false
                self.polishTask = nil
                Diagnostics.log("polish [already done while speaking, 0 ms]")
                return
            }
            let (stitchedPrefix, remainingTail) = Self.consumeCached(from: rawSegment, segments: self.cachedSegments)
            self.cachedSegments = []
            var polishedTail: String?
            var source = "cached"
            if Cleanup.words(remainingTail).count >= 2 {
                let context = String((unpolished.context + (stitchedPrefix.isEmpty ? "" : " " + stitchedPrefix)).suffix(200))
                if let result = await polisher.clean(remainingTail, vocabulary: vocabulary, apiKey: apiKey, mode: mode, contextBefore: context, context: writing, timeout: 6) {
                    polishedTail = result.text
                    source = result.source
                }
            }
            guard !Task.isCancelled else { return }
            self.isPolishing = false
            self.polishTask = nil
            if polishedTail == nil, Preferences.polishKeyRejected {
                self.report(Preferences.polishKeyRejectedMessage)
            }
            let tailFinal = polishedTail ?? remainingTail
            let combined: String
            if stitchedPrefix.isEmpty {
                guard let polishedTail else { return }
                combined = polishedTail
            } else if tailFinal.isEmpty {
                combined = stitchedPrefix
            } else {
                combined = stitchedPrefix + " " + tailFinal
            }
            let elapsed = Int((ContinuousClock.now - started) / .milliseconds(1))
            if combined != rawSegment {
                let applied = self.applySegmentPolish(rawSegment, combined)
                if Preferences.saveDiagnosticAudio {
                    Diagnostics.log("polish [\(source) \(elapsed) ms, applied=\(applied)]: \(rawSegment) -> \(combined)")
                } else {
                    Diagnostics.log("polish [\(source) \(elapsed) ms, applied=\(applied)]")
                }
            } else {
                _ = self.applySegmentPolish(rawSegment, combined)
                Diagnostics.log("polish [\(source) \(elapsed) ms]: unchanged")
            }
        }
    }

    static func consumeCached(from raw: String, segments: [(raw: String, polished: String)]) -> (prefix: String, remaining: String) {
        var remaining = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var polishedParts: [String] = []
        for segment in segments {
            let needle = segment.raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !needle.isEmpty, remaining.hasPrefix(needle) else { break }
            let after = remaining.dropFirst(needle.count)
            guard after.isEmpty || after.first?.isWhitespace == true else { break }
            polishedParts.append(segment.polished.trimmingCharacters(in: .whitespacesAndNewlines))
            remaining = after.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return (polishedParts.joined(separator: " "), remaining)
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
