import AVFoundation
import CoreML
import FluidAudio
import Foundation

if CommandLine.arguments[1] == "reformat" {
    let earlier = try JSONDecoder().decode([String: Result].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
    try save(earlier.mapValues { Result(phrases: $0.phrases, ms: $0.ms) }, to: URL(fileURLWithPath: CommandLine.arguments[3]))
    print("reformatted \(earlier.count) clips")
    exit(0)
}

let clips = URL(fileURLWithPath: CommandLine.arguments[1])
let models = URL(fileURLWithPath: CommandLine.arguments[2])
let terms = try String(contentsOfFile: CommandLine.arguments[3], encoding: .utf8).split(separator: "\n").map(String.init).filter { !$0.isEmpty }
let output = URL(fileURLWithPath: CommandLine.arguments[4])

let minimumSamples = 4_800
let closingSilence = 6_400
let shortestClip = 20_000

let configuration = AsrModels.defaultConfiguration()
configuration.computeUnits = .cpuOnly
let manager = AsrManager(config: .default)
try await manager.loadModels(AsrModels.loadLocal(from: models.appending(path: "parakeet-tdt-ctc-110m"), version: .tdtCtc110m, configuration: configuration))

func loadCtc(from folder: URL) throws -> CtcModels {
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

let ctcModels = try loadCtc(from: models.appending(path: "parakeet-ctc-110m-coreml"))
let spotter = CtcKeywordSpotter(models: ctcModels)
let booster = try await VocabularyBoostingSession(
    vocabulary: CustomVocabularyContext(terms: terms.map(TermCasing.parse).map { CustomVocabularyTerm(text: $0.term, aliases: $0.aliases.isEmpty ? nil : $0.aliases) }, minSimilarity: 0.7),
    ctcModels: ctcModels,
    thresholds: .init(cbw: ProcessInfo.processInfo.environment["BOOST_CBW"].flatMap(Float.init) ?? 1)
)
let casing = TermCasing(terms)

func recognize(_ audio: [Float]) async throws -> (text: String, confidence: Float) {
    let audio = ForegroundGate.boosted(audio)
    var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
    let result = try await manager.transcribe(audio, decoderState: &state)
    let boosted = await booster.rescore(text: result.text, tokenTimings: result.tokenTimings ?? [], audioSamples: audio)
    var text = boosted?.text ?? result.text
    if DigitRepair.needed(text), let timings = result.tokenTimings {
        let spot = try await spotter.spotKeywordsWithLogProbs(audioSamples: audio, customVocabulary: CustomVocabularyContext(terms: []))
        let heard = DigitRepair.ctcWords(logProbs: spot.logProbs, frameDuration: spot.frameDuration, vocabulary: ctcModels.vocabulary, blank: spotter.blankId)
        text = DigitRepair.repair(text, words: DigitRepair.words(fromPieces: timings.map { ($0.token, $0.startTime, $0.endTime) }), heard: heard)
    }
    return (casing.apply(to: text), result.confidence)
}

func samples(of url: URL) throws -> SampleBuffer {
    let file = try AVAudioFile(forReading: url)
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buffer)
    let samples = SampleBuffer()
    samples.append(buffer)
    return samples
}

func phrases(in samples: SampleBuffer) async throws -> [String] {
    var detector = PauseDetector()
    var gate = ForegroundGate()
    var phraseStart = 0
    var heard: [String] = []
    let end = samples.count
    while phraseStart < end {
        let cut = detector.nextCut(in: samples, after: phraseStart) ?? end
        let lastCut = cut >= end
        var audio = samples.slice(phraseStart..<cut)
        guard cut - phraseStart >= (lastCut ? minimumSamples / 3 : minimumSamples), let needed = gate.confidenceNeeded(for: audio) else {
            phraseStart = cut
            continue
        }
        if lastCut, cut - detector.lastSpeech <= 2 * PauseDetector.window {
            audio += repeatElement(0, count: closingSilence)
        }
        if audio.count < shortestClip {
            audio += repeatElement(0, count: shortestClip - audio.count)
        }
        let result = try await recognize(audio)
        if result.confidence >= needed { heard.append(result.text) }
        phraseStart = cut
    }
    return heard
}

struct Result: Codable {
    let phrases: [String]
    let heard: String
    let written: String
    let ms: Int

    init(phrases: [String], ms: Int) {
        self.phrases = phrases
        heard = phrases.joined(separator: " ")
        written = typed(phrases)
        self.ms = ms
    }
}

func typed(_ phrases: [String]) -> String {
    let written = phrases.map(SpokenText.format).filter { !$0.isEmpty }.reduce("") { typed, phrase in
        guard let last = typed.last else { return phrase }
        if last.isNewline { return typed + SpokenText.bulleted(phrase.prefix(1).uppercased() + phrase.dropFirst()) }
        let gap = phrase.first?.isNewline == true ? "" : " "
        if SpokenText.continues(phrase, after: typed) {
            return typed.dropLast() + gap + SpokenText.continuing(last == "?" ? SpokenText.asking(phrase) : phrase)
        }
        if phrase.first?.isNewline == true, SpokenText.endsListLine(typed) { return typed.dropLast() + phrase }
        if ".!?".contains(last) { return typed + gap + phrase.prefix(1).uppercased() + phrase.dropFirst() }
        return typed + gap + SpokenText.continuing(SpokenText.carrying(phrase, sentence: SpokenText.openSentence(in: typed)))
    }
    return SpokenText.ending(written.prefix(1).uppercased() + written.dropFirst())
}

func save(_ results: [String: Result], to output: URL) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(results).write(to: output)
}

func recognizeLive(_ audio: [Float]) async throws -> String {
    var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
    return SpokenText.format(casing.apply(to: try await manager.transcribe(ForegroundGate.boosted(audio), decoderState: &state).text))
}

func chunk(_ audio: ArraySlice<Float>) -> AVAudioPCMBuffer {
    let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(audio.count, 1)))!
    buffer.frameLength = AVAudioFrameCount(audio.count)
    audio.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: audio.count) }
    return buffer
}

let extraCost = Int(ProcessInfo.processInfo.environment["GUESS_COST_MS"] ?? "0")! * 16

func firstWordDelay(_ all: [Float], refresh: Int, early: Int) async throws -> Int? {
    let samples = SampleBuffer()
    var detector = PauseDetector()
    var phraseStart = 0
    var heard = 0
    var spoke = false
    var guess: [Substring] = []
    var onset: Int?
    var now = 0
    func advance(to time: Int) {
        let from = min(now, all.count), to = min(time, all.count)
        if to > from { samples.append(chunk(all[from..<to])) }
        now = time
    }
    func elapsed(_ work: () async throws -> String) async rethrows -> String {
        let started = ContinuousClock.now
        let text = try await work()
        advance(to: now + Int((ContinuousClock.now - started) / .microseconds(1)) * 16 / 1000 + extraCost)
        return text
    }
    while now < all.count + 32_000 {
        advance(to: now + 1_280)
        let finished = now >= all.count
        let end = samples.count
        let cut = detector.nextCut(in: samples, after: phraseStart) ?? (finished ? end : nil)
        if onset == nil, detector.lastSpeech > 0 { onset = detector.lastSpeech - PauseDetector.window }
        if let cut {
            if cut - phraseStart >= minimumSamples {
                var audio = samples.slice(phraseStart..<cut)
                if audio.count < shortestClip { audio += repeatElement(0, count: shortestClip - audio.count) }
                let text = try await elapsed { try await recognize(audio).text }
                if !SpokenText.format(text).isEmpty, let onset { return now - onset }
            }
            phraseStart = cut
            heard = cut
            spoke = false
            guess = []
            if finished { return nil }
            continue
        }
        if end - phraseStart >= minimumSamples, end - heard >= (spoke ? refresh : early), detector.lastSpeech > heard {
            heard = end
            let audio = samples.slice(phraseStart..<end)
            let words = try await elapsed { try await recognizeLive(audio) }.split(separator: " ")
            spoke = spoke || !words.isEmpty
            if let first = words.first, guess.first == first, let onset { return now - onset }
            guess = words
        }
    }
    return nil
}

if CommandLine.arguments.count > 5, CommandLine.arguments[5] == "first-word" {
    let names = try FileManager.default.contentsOfDirectory(atPath: clips.path).filter { $0.hasSuffix(".wav") }.sorted().enumerated().filter { $0.offset % 3 == 0 }.map(\.element)
    var delays: [Int] = []
    for name in names {
        let buffer = try samples(of: clips.appending(path: name))
        if let delay = try await firstWordDelay(buffer.slice(0..<buffer.count), refresh: 8_000, early: 4_000) {
            delays.append(delay * 1000 / 16_000)
        }
    }
    delays.sort()
    print("First word on screen after speech starts (keyboard pace, \(extraCost / 16) ms added per guess): median \(delays[delays.count / 2]) ms, slowest tenth \(delays[delays.count * 9 / 10]) ms, \(delays.count) of \(names.count) clips")
    exit(0)
}

let shard = ProcessInfo.processInfo.environment["SHARD"].map { $0.split(separator: "/").compactMap { Int($0) } } ?? [0, 1]
let names = try FileManager.default.contentsOfDirectory(atPath: clips.path).filter { $0.hasSuffix(".wav") }.sorted()
    .enumerated().filter { $0.offset % shard[1] == shard[0] }.map(\.element)
var results: [String: Result] = [:]
for name in names {
    let started = ContinuousClock.now
    let heard = try await phrases(in: samples(of: clips.appending(path: name)))
    results[name] = Result(phrases: heard, ms: Int((ContinuousClock.now - started) / .milliseconds(1)))
}
try save(results, to: output)
print("transcribed \(names.count) clips")
