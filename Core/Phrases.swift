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
    private static let pauseWindows = 9
    private static let shortestSpokenPhrase = 10
    private static let floorWindows = 50
    private static let longestPhrase = 16_000 * 25

    private var scanned = 0
    private(set) var lastSpeech = 0
    private var recent: [Float] = []
    private var heardSpeech = false
    private var quietWindows = 0
    private var speechWindows = 0

    mutating func nextCut(in samples: SampleBuffer, after committed: Int) -> Int? {
        let end = samples.count
        while scanned + Self.window <= end {
            let level = Self.rms(samples.slice(scanned..<scanned + Self.window))
            scanned += Self.window
            recent.append(level)
            if recent.count > Self.floorWindows { recent.removeFirst() }
            let floor = recent.min() ?? level
            if level > max(floor * 3.5, 0.00015) {
                heardSpeech = true
                quietWindows = 0
                speechWindows += 1
                lastSpeech = scanned
            } else {
                quietWindows += 1
            }
            let pausedAfterAPhrase = heardSpeech && quietWindows >= Self.pauseWindows && speechWindows >= Self.shortestSpokenPhrase
            if pausedAfterAPhrase || scanned - committed >= Self.longestPhrase {
                heardSpeech = false
                quietWindows = 0
                speechWindows = 0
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
    private let exactFixes: [String: String]
    private let fixes: [(pattern: NSRegularExpression, term: String)]
    private static let tokenPattern = try! NSRegularExpression(pattern: "(?<![\\w.])[A-Za-z0-9]+(?:[.\\-][A-Za-z0-9]+)*(?![\\w])")

    init(_ entries: [String], brands: [String] = []) {
        var exact: [String: String] = [:]
        for brand in brands {
            let trimmed = brand.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.contains(" ") else { continue }
            exact[trimmed.lowercased()] = trimmed
        }
        var regexPairs: [(spelling: String, term: String)] = []
        for entry in entries {
            let (term, aliases) = Self.parse(entry)
            let spellings = (term.dropFirst().contains(where: \.isUppercase) ? [term] : []) + aliases
            for spelling in spellings {
                if !spelling.contains(" "), !term.contains(" "),
                   spelling.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }) {
                    exact[spelling.lowercased()] = term
                } else {
                    regexPairs.append((spelling: spelling, term: term))
                }
            }
        }
        exactFixes = exact
        fixes = regexPairs.compactMap { spelling, term in
            let pattern = "(?<![\\w.])" + NSRegularExpression.escapedPattern(for: spelling) + "(?![\\w])"
            return (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)).map { ($0, term) }
        }
    }

    static func parse(_ entry: String) -> (term: String, aliases: [String]) {
        let parts = entry.components(separatedBy: " = ")
        let aliases = parts.dropFirst().joined(separator: " = ").split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return (parts[0].trimmingCharacters(in: .whitespaces), aliases)
    }

    func apply(to text: String) -> String {
        var result = text
        if !exactFixes.isEmpty, !result.isEmpty {
            let ns = result as NSString
            let matches = Self.tokenPattern.matches(in: result, range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                let mutable = NSMutableString(string: result)
                for match in matches.reversed() {
                    let token = ns.substring(with: match.range)
                    if let replacement = exactFixes[token.lowercased()], replacement != token {
                        mutable.replaceCharacters(in: match.range, with: replacement)
                    }
                }
                result = mutable as String
            }
        }
        return fixes.reduce(result) { text, fix in
            fix.pattern.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: NSRegularExpression.escapedTemplate(for: fix.term))
        }
    }
}

struct ForegroundGate {
    static let share: Float = 0.35
    static let quietShare: Float = 0.2
    static let whisperShare: Float = 0.06
    static let quietRoomWhisperShare: Float = 0.02
    static let noisyBackground: Float = 0.62
    static let sure: Float = 0.85
    private var loudest: Float = 0

    mutating func confidenceNeeded(for audio: [Float]) -> Float? {
        let levels = Self.windowLevels(audio)
        guard !levels.isEmpty else { return nil }
        let level = levels[max(0, levels.count - 2)]
        let floor = levels[0]
        loudest = max(loudest, level)
        if level >= loudest * Self.share {
            return floor > 0.01 && level > floor * 1.05 && level < floor * 8 ? Self.noisyBackground : 0
        }
        if level >= loudest * Self.quietShare { return Self.sure }
        let minShare = floor <= 0.0002 ? Self.quietRoomWhisperShare : Self.whisperShare
        if level >= loudest * minShare, level >= max(floor * 4, 0.00018) { return Self.sure }
        return nil
    }

    static func boosted(_ audio: [Float]) -> [Float] {
        let level = voiceLevel(audio)
        guard level >= 0.00012 else { return audio }
        let gain = min(maximumGain, spokenLevel / level)
        return gain >= minimumGain ? audio.map { max(-1, min(1, $0 * gain)) } : audio
    }

    private static let spokenLevel: Float = 0.1
    private static let minimumGain: Float = 2
    private static let maximumGain: Float = 150

    static func voiceLevel(_ audio: [Float]) -> Float {
        let levels = windowLevels(audio)
        guard !levels.isEmpty else { return 0 }
        return levels[max(0, levels.count - 2)]
    }

    private static func windowLevels(_ audio: [Float]) -> [Float] {
        let window = PauseDetector.window
        guard audio.count >= window else { return [] }
        return stride(from: 0, through: audio.count - window, by: window).map { start in
            (audio[start..<start + window].reduce(0) { $0 + $1 * $1 } / Float(window)).squareRoot()
        }.sorted()
    }
}

struct TimedWord: Equatable {
    let text: String
    let start: Double
    let end: Double

    var middle: Double { (start + end) / 2 }
    var digit: Int? { DigitRepair.value(of: text) }
}

enum DigitRepair {
    private static let names = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]
    private static let boundary = "\u{2581}"

    static func value(of word: String) -> Int? {
        let key = word.lowercased().trimmingCharacters(in: .punctuationCharacters)
        return key == "oh" || key == "o" ? 0 : names.firstIndex(of: key)
    }

    static func needed(_ text: String) -> Bool {
        text.split(separator: " ").count { value(of: String($0)) != nil } >= 2
    }

    static func words(fromPieces pieces: [(token: String, start: Double, end: Double)]) -> [TimedWord] {
        var words: [TimedWord] = []
        for piece in pieces {
            let text = piece.token.replacingOccurrences(of: boundary, with: "").trimmingCharacters(in: .whitespaces)
            if piece.token.hasPrefix(boundary) || piece.token.hasPrefix(" ") || words.isEmpty {
                words.append(TimedWord(text: text, start: piece.start, end: piece.end))
            } else if let last = words.popLast() {
                words.append(TimedWord(text: last.text + text, start: last.start, end: piece.end))
            }
        }
        return words.filter { !$0.text.isEmpty }
    }

    static func ctcWords(logProbs: [[Float]], frameDuration: Double, vocabulary: [Int: String], blank: Int) -> [TimedWord] {
        var pieces: [(token: String, start: Double, end: Double)] = []
        var previous = -1
        for (frame, scores) in logProbs.enumerated() {
            guard let best = scores.indices.max(by: { scores[$0] < scores[$1] }) else { continue }
            if best != blank, best != previous, let token = vocabulary[best] {
                pieces.append((token, Double(frame) * frameDuration, Double(frame + 1) * frameDuration))
            }
            previous = best
        }
        return words(fromPieces: pieces)
    }

    static func repair(_ text: String, words: [TimedWord], heard: [TimedWord]) -> String {
        let fills = words.indices.compactMap { index -> [Int]? in
            guard let digit = words[index].digit else { return nil }
            return fill(after: index, in: words, heard: heard).map { [digit] + $0 } ?? [digit]
        }
        let spoken = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard spoken.count { value(of: $0) != nil } == fills.count, fills.contains(where: { $0.count > 1 }) else { return text }
        var remaining = fills[...]
        return spoken.map { word in
            guard value(of: word) != nil, let fill = remaining.popFirst(), fill.count > 1 else { return word }
            let lead = word.prefix { !$0.isLetter }
            let tail = word.reversed().prefix { !$0.isLetter }.reversed()
            let core = word.dropFirst(lead.count).dropLast(tail.count)
            let extra = fill.dropFirst().map { names[$0] }.joined(separator: " ")
            return lead + core + " " + extra + String(tail)
        }.joined(separator: " ")
    }

    private static func fill(after index: Int, in words: [TimedWord], heard: [TimedWord]) -> [Int]? {
        let word = words[index]
        guard let digit = word.digit,
              let match = heard.indices.filter({ heard[$0].digit == digit && abs(heard[$0].middle - word.middle) < 0.5 })
                .min(by: { abs(heard[$0].middle - word.middle) < abs(heard[$1].middle - word.middle) })
        else { return nil }
        let next = index + 1 < words.count ? words[index + 1].digit : nil
        var extra: [Int] = []
        for following in heard[(match + 1)...] {
            guard let value = following.digit else { break }
            if value == next { return extra.isEmpty ? nil : extra }
            extra.append(value)
            if extra.count > 3 { return nil }
        }
        return !extra.isEmpty && extra.allSatisfy { $0 == digit } ? extra : nil
    }
}
