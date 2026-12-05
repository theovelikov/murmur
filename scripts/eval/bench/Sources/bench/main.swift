import AVFoundation
import CoreML
import FluidAudio
import Foundation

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

let booster = try await VocabularyBoostingSession(
    vocabulary: CustomVocabularyContext(terms: terms.map { CustomVocabularyTerm(text: $0) }, minSimilarity: 0.7),
    ctcModels: loadCtc(from: models.appending(path: "parakeet-ctc-110m-coreml"))
)
let casing = TermCasing(terms)

func recognize(_ audio: [Float]) async throws -> String {
    var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
    let result = try await manager.transcribe(audio, decoderState: &state)
    let boosted = await booster.rescore(text: result.text, tokenTimings: result.tokenTimings ?? [], audioSamples: audio)
    return casing.apply(to: boosted?.text ?? result.text)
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
        guard cut - phraseStart >= (lastCut ? minimumSamples / 3 : minimumSamples), gate.keeps(audio) else {
            phraseStart = cut
            continue
        }
        if lastCut, cut - detector.lastSpeech <= 2 * PauseDetector.window {
            audio += repeatElement(0, count: closingSilence)
        }
        if audio.count < shortestClip {
            audio += repeatElement(0, count: shortestClip - audio.count)
        }
        heard.append(try await recognize(audio))
        phraseStart = cut
    }
    return heard
}

struct Result: Encodable {
    let heard: String
    let written: String
    let ms: Int
}

func recognizeLive(_ audio: [Float]) async throws -> String {
    var state = TdtDecoderState.make(decoderLayers: await manager.decoderLayerCount)
    return SpokenText.format(casing.apply(to: try await manager.transcribe(audio, decoderState: &state).text))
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
                let text = try await elapsed { try await recognize(audio) }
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

let names = try FileManager.default.contentsOfDirectory(atPath: clips.path).filter { $0.hasSuffix(".wav") }.sorted()
var results: [String: Result] = [:]
for name in names {
    let started = ContinuousClock.now
    let heard = try await phrases(in: samples(of: clips.appending(path: name)))
    let written = heard.map(SpokenText.format).filter { !$0.isEmpty }.reduce("") { typed, phrase in
        let continues = typed.hasSuffix(".") && phrase.first?.isLowercase == true
        let open = !typed.isEmpty && !".!?".contains(typed.last!)
        return typed.isEmpty ? phrase : (continues ? String(typed.dropLast()) : typed) + " " + (open || continues ? SpokenText.continuing(phrase) : phrase)
    }
    let elapsed = ContinuousClock.now - started
    results[name] = Result(heard: heard.joined(separator: " "), written: SpokenText.ending(written.prefix(1).uppercased() + written.dropFirst()), ms: Int(elapsed / .milliseconds(1)))
}
let encoder = JSONEncoder()
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
try encoder.encode(results).write(to: output)
print("transcribed \(names.count) clips")
