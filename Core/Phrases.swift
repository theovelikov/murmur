import AVFoundation
import Foundation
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
            if level > max(floor * 3, 0.001) {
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

struct ForegroundGate {
    static let share: Float = 0.4
    private var loudest: Float = 0

    mutating func keeps(_ audio: [Float]) -> Bool {
        let level = Self.voiceLevel(audio)
        loudest = max(loudest, level)
        return level >= loudest * Self.share
    }

    static func voiceLevel(_ audio: [Float]) -> Float {
        let window = PauseDetector.window
        let levels = stride(from: 0, through: audio.count - window, by: window).map { start in
            (audio[start..<start + window].reduce(0) { $0 + $1 * $1 } / Float(window)).squareRoot()
        }.sorted()
        guard !levels.isEmpty else { return 0 }
        return levels[(levels.count - 1) * 9 / 10]
    }
}
