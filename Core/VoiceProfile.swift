import CoreML
import FluidAudio
import Foundation

struct VoicePrint: Sendable, Equatable {
    let whole: [Float]
    let loud: [Float]
}

struct VoiceProfile: Codable, Sendable, Equatable {
    struct Voice: Codable, Sendable, Equatable {
        var id = UUID()
        var whole: [Float]
        var loud: [Float]
        var seconds: Double
        var recordings: Int
        var lastRecording: UUID
    }

    static let ownerMatch: Float = 0.33
    static let sameVoice: Float = 0.5
    static let ownerSeconds: Double = 30
    static let ownerRecordings = 3
    static let shortestPrint = 8_000
    static let shortestLesson = 24_000
    private static let memorySeconds: Double = 300
    private static let voiceLimit = 4
    private static let file = AppGroup.container.appending(path: "voice-profile.json")

    private(set) var voices: [Voice] = []
    private(set) var ownerID: UUID?

    var owner: Voice? {
        voices.first { $0.id == ownerID }
    }

    func match(_ print: VoicePrint) -> Float? {
        guard let owner else { return nil }
        return max(Self.cosine(print.whole, owner.whole), Self.cosine(print.loud, owner.loud))
    }

    func accepts(_ print: VoicePrint) -> Bool {
        (match(print) ?? 1) >= Self.ownerMatch
    }

    mutating func hear(_ print: VoicePrint, samples: Int, recording: UUID) -> Bool {
        let accepted = accepts(print)
        if samples >= Self.shortestLesson {
            learn(print, seconds: Double(samples) / 16_000, recording: recording)
        }
        return accepted
    }

    mutating func learn(_ print: VoicePrint, seconds: Double, recording: UUID) {
        defer { elect() }
        let nearest = voices.indices.max { Self.cosine(print.whole, voices[$0].whole) < Self.cosine(print.whole, voices[$1].whole) }
        guard let nearest, Self.cosine(print.whole, voices[nearest].whole) >= Self.sameVoice else {
            let others = voices.indices.filter { voices[$0].id != ownerID }
            if voices.count >= Self.voiceLimit, let weakest = others.min(by: { Self.weaker(voices[$0], voices[$1]) }) {
                voices.remove(at: weakest)
            }
            voices.append(Voice(whole: print.whole, loud: print.loud, seconds: seconds, recordings: 1, lastRecording: recording))
            return
        }
        var voice = voices[nearest]
        let weight = Float(seconds / min(voice.seconds + seconds, Self.memorySeconds))
        voice.whole = Self.blend(voice.whole, print.whole, weight: weight)
        voice.loud = Self.blend(voice.loud, print.loud, weight: weight)
        voice.seconds += seconds
        if voice.lastRecording != recording {
            voice.recordings += 1
            voice.lastRecording = recording
        }
        voices[nearest] = voice
    }

    private mutating func elect() {
        let eligible = voices.filter { $0.recordings >= Self.ownerRecordings && $0.seconds >= Self.ownerSeconds }
        guard let best = eligible.max(by: Self.weaker) else { return }
        if let owner, owner.id != best.id, best.recordings < 2 * owner.recordings { return }
        ownerID = best.id
    }

    static func load() -> VoiceProfile {
        (try? JSONDecoder().decode(VoiceProfile.self, from: Data(contentsOf: file))) ?? VoiceProfile()
    }

    func save() {
        try? JSONEncoder().encode(self).write(to: Self.file, options: .atomic)
    }

    static func cosine(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot: Float = 0
        var normA: Float = 0
        var normB: Float = 0
        for index in a.indices {
            dot += a[index] * b[index]
            normA += a[index] * a[index]
            normB += b[index] * b[index]
        }
        return dot / max((normA * normB).squareRoot(), 1e-9)
    }

    private static func weaker(_ a: Voice, _ b: Voice) -> Bool {
        (a.recordings, a.seconds) < (b.recordings, b.seconds)
    }

    private static func blend(_ old: [Float], _ new: [Float], weight: Float) -> [Float] {
        let mixed = zip(old, new).map { $0 * (1 - weight) + $1 * weight }
        let norm = max(mixed.reduce(0) { $0 + $1 * $1 }.squareRoot(), 1e-9)
        return mixed.map { $0 / norm }
    }
}

struct VoicePrinter: Sendable {
    private let embedder: CampPlusEmbedder
    private static let frame = 1_600
    private static let loudSpan: Float = 10
    private static let longestPrint = 128_000
    private static let piece = 16_000

    static func load(from folder: URL) throws -> VoicePrinter {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        let models = CampPlusModels(
            preprocessor: try MLModel(contentsOf: folder.appending(path: "CamPlusPreprocessor_v2.mlmodelc"), configuration: configuration),
            model: try MLModel(contentsOf: folder.appending(path: "CamPlusPlus_v2.mlmodelc"), configuration: configuration)
        )
        return VoicePrinter(embedder: CampPlusEmbedder(models: models))
    }

    func print(of audio: [Float]) async throws -> VoicePrint {
        VoicePrint(whole: try await embedder.embed(audio: Self.spread(audio)), loud: try await embedder.embed(audio: Self.loudest(audio)))
    }

    static func spread(_ audio: [Float]) -> [Float] {
        guard audio.count > longestPrint else { return audio }
        let pieces = audio.count / piece
        let kept = longestPrint / piece
        return (0..<kept).flatMap { index in
            let start = index * pieces / kept * piece
            return audio[start..<start + piece]
        }
    }

    static func loudest(_ audio: [Float]) -> [Float] {
        guard audio.count >= 2 * frame else { return audio }
        let starts = Array(stride(from: 0, through: audio.count - frame, by: frame))
        let levels = starts.map { start in
            (audio[start..<start + frame].reduce(0) { $0 + $1 * $1 } / Float(frame)).squareRoot()
        }
        let cutoff = levels.sorted()[levels.count - 2] * pow(10, -loudSpan / 20)
        let loud = zip(starts, levels).filter { $0.1 >= cutoff }
        let picked = loud.sorted { $0.1 > $1.1 }.prefix(longestPrint / frame).map(\.0).sorted()
        guard picked.count * frame >= VoiceProfile.shortestPrint else { return spread(audio) }
        return picked.flatMap { audio[$0..<$0 + frame] }
    }
}

struct VoiceGate {
    private let printer: VoicePrinter
    private(set) var profile: VoiceProfile
    private let recording = UUID()
    private var live: (samples: Int, accepted: Bool)?

    init(printer: VoicePrinter, profile: VoiceProfile) {
        self.printer = printer
        self.profile = profile
    }

    mutating func keeps(_ phrase: [Float]) async -> Bool {
        live = nil
        guard phrase.count >= VoiceProfile.shortestPrint, let print = try? await printer.print(of: phrase) else { return true }
        let knewOwner = profile.owner != nil
        let match = profile.match(print)
        let accepted = profile.hear(print, samples: phrase.count, recording: recording)
        if let match, !accepted {
            Diagnostics.log("voice \(String(format: "%.2f", match)) is not the owner's, phrase skipped")
        }
        if !knewOwner, profile.owner != nil {
            Diagnostics.log("voice learned the owner after \(profile.owner?.recordings ?? 0) recordings")
        }
        return accepted
    }

    mutating func mayShow(_ phrase: [Float]) async -> Bool {
        guard profile.owner != nil, phrase.count >= VoiceProfile.shortestPrint else { return true }
        if let live, phrase.count < 2 * live.samples { return live.accepted }
        guard let print = try? await printer.print(of: phrase) else { return true }
        let accepted = profile.accepts(print)
        live = (phrase.count, accepted)
        return accepted
    }
}
