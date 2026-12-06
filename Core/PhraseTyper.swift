import Foundation

@MainActor
protocol TypingTarget {
    var textBefore: String { get }
    var selection: String { get }
    func type(_ text: String)
    func deleteBackward()
}

@MainActor
struct PhraseTyper {
    private var typed = ""
    private var earlier = ""
    private var lead = ""
    private var capitalize = false
    private var detached = false
    private var guess: [Substring] = []
    private var settled: [Substring] = []
    private var flushed: [Substring]?
    private var replaced = ""
    private var mayReplace = true
    private var asked = false
    private var trimmedMark: Character?
    private var opened = ""
    private var onNewLine = false
    private var priorContext = ""
    private var capturedContext = false
    private var polishedCount = 0

    var recordedText: String { earlier }
    var contextBeforeRecording: String { priorContext }

    var unpolishedForPolish: (raw: String, context: String) {
        guard !detached, polishedCount < earlier.count else { return ("", "") }
        let prefix = String(earlier.prefix(polishedCount))
        let suffix = String(earlier.dropFirst(polishedCount)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !suffix.isEmpty else { return ("", "") }
        let context = String((priorContext + prefix).suffix(200))
        return (suffix, context)
    }

    mutating func show(_ text: String, final: Bool, in target: TypingTarget) {
        defer { if final { finishPhrase() } }
        let words = text.split(separator: " ")
        if final, let flushed {
            writeRest(of: words, after: flushed, in: target)
            return
        }
        guard !detached else { return }
        if final {
            settled = words
        } else {
            let agreed = Array(zip(guess, words).prefix { $0 == $1 }.map(\.0))
            guess = words
            let unchanged = zip(settled, agreed).prefix { $0 == $1 }.count
            let changesTyped = !words.starts(with: settled)
            if settled.count - unchanged <= Self.liveRewriteLimit {
                if agreed.count > settled.count || changesTyped { settled = agreed }
            } else if agreed.count > settled.count {
                settled += agreed.dropFirst(Self.end(of: settled, in: agreed))
            }
        }
        write(settled.joined(separator: " "), in: target)
        if final, detached, let flushed {
            writeRest(of: words, after: flushed, in: target)
        }
        if final, typed.isEmpty, earlier.isEmpty, !replaced.isEmpty {
            target.type(replaced)
            replaced = ""
        }
    }

    mutating func flush(in target: TypingTarget, typingGuess: Bool) {
        guard !detached, !typed.isEmpty || !guess.isEmpty else { return }
        if typingGuess, guess.count > settled.count, guess.starts(with: settled) { settled = guess }
        write(settled.joined(separator: " "), in: target)
        detached = true
        flushed = flushed ?? settled
        earlier = ""
        polishedCount = 0
    }

    mutating func startRecording() {
        earlier = ""
        replaced = ""
        mayReplace = true
        priorContext = ""
        capturedContext = false
        polishedCount = 0
        reset()
    }

    @discardableResult
    mutating func applySegmentPolish(rawSegment: String, polished: String, in target: TypingTarget) -> Bool {
        let expected = rawSegment.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = polished.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expected.isEmpty, !cleaned.isEmpty, !detached, typed.isEmpty, target.selection.isEmpty,
              polishedCount < earlier.count
        else { return false }
        let prefix = String(earlier.prefix(polishedCount))
        let currentRaw = String(earlier.dropFirst(polishedCount))
        guard currentRaw.trimmingCharacters(in: .whitespacesAndNewlines) == expected else { return false }
        let leading = String(currentRaw.prefix { $0.isWhitespace })
        let wantedSegment = leading + cleaned
        if wantedSegment == currentRaw {
            polishedCount = earlier.count
            return true
        }
        let before = target.textBefore
        let visible = min(before.count, currentRaw.count)
        guard visible > 0, before.suffix(visible) == currentRaw.suffix(visible) else { return false }
        let kept = zip(currentRaw, wantedSegment).prefix { $0 == $1 }.count
        for _ in 0..<(currentRaw.count - kept) { target.deleteBackward() }
        let fresh = String(wantedSegment.dropFirst(kept))
        if !fresh.isEmpty { target.type(fresh) }
        earlier = prefix + wantedSegment
        polishedCount = earlier.count
        return true
    }

    @discardableResult
    mutating func replaceRecording(with polished: String, in target: TypingTarget) -> Bool {
        let cleaned = polished.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !earlier.isEmpty, !cleaned.isEmpty, !detached, target.selection.isEmpty else { return false }
        let before = target.textBefore
        let visible = min(before.count, earlier.count)
        guard visible > 0, before.suffix(visible) == earlier.suffix(visible) else { return false }
        let leading = String(earlier.prefix { $0.isWhitespace })
        let wanted = leading + cleaned
        guard wanted != earlier else {
            polishedCount = earlier.count
            return false
        }
        let kept = zip(earlier, wanted).prefix { $0 == $1 }.count
        for _ in 0..<(earlier.count - kept) { target.deleteBackward() }
        let fresh = String(wanted.dropFirst(kept))
        if !fresh.isEmpty { target.type(fresh) }
        earlier = wanted
        polishedCount = earlier.count
        return true
    }

    mutating func discardRecording(in target: TypingTarget) {
        let mine = earlier + (detached ? "" : typed)
        let before = target.textBefore
        let visible = min(before.count, mine.count)
        if visible > 0, target.selection.isEmpty, before.suffix(visible) == mine.suffix(visible) {
            for _ in mine { target.deleteBackward() }
            if !replaced.isEmpty { target.type(replaced) }
        }
        startRecording()
    }

    private mutating func write(_ text: String, in target: TypingTarget) {
        if typed.isEmpty {
            guard !text.isEmpty else { return }
            if !capturedContext {
                priorContext = String(target.textBefore.suffix(200))
                capturedContext = true
            }
            begin(after: target.textBefore)
            if SpokenText.continues(text, after: earlier), target.selection.isEmpty, target.textBefore.hasSuffix(earlier.suffix(8)) {
                asked = earlier.last == "?"
                target.deleteBackward()
                trimmedMark = earlier.removeLast()
                polishedCount = min(polishedCount, earlier.count)
                capitalize = false
            } else if text.first?.isNewline == true, SpokenText.endsListLine(earlier), target.selection.isEmpty, target.textBefore.hasSuffix(earlier.suffix(8)) {
                target.deleteBackward()
                trimmedMark = earlier.removeLast()
                polishedCount = min(polishedCount, earlier.count)
            }
        }
        let text = onNewLine ? SpokenText.bulleted(text) : text
        let carried = asked ? SpokenText.asking(text) : opened.isEmpty ? text : SpokenText.carrying(text, sentence: opened)
        let cased = capitalize ? (Self.keepsCase(text) ? text : text.prefix(1).uppercased() + text.dropFirst()) : SpokenText.continuing(carried)
        let wanted = text.isEmpty ? "" : (text.first?.isNewline == true ? "" : lead) + cased
        let kept = zip(typed, wanted).prefix { $0 == $1 }.count
        let stale = typed.count - kept
        guard typed.isEmpty && mayReplace || target.selection.isEmpty && target.textBefore.hasSuffix(typed.suffix(max(stale, 8))) else {
            detached = true
            flushed = flushed ?? typed.split(separator: " ")
            replaced = ""
            return
        }
        if typed.isEmpty, mayReplace {
            replaced = target.selection
            mayReplace = false
        }
        for _ in 0..<stale { target.deleteBackward() }
        let fresh = String(wanted.dropFirst(kept))
        if !fresh.isEmpty { target.type(fresh) }
        typed = wanted
        if typed.isEmpty, let mark = trimmedMark {
            target.type(String(mark))
            earlier.append(mark)
            trimmedMark = nil
            asked = false
        }
    }

    private mutating func writeRest(of words: [Substring], after flushed: [Substring], in target: TypingTarget) {
        let rest = words.dropFirst(Self.end(of: flushed, in: words))
        reset()
        write(rest.joined(separator: " "), in: target)
    }

    private static let liveRewriteLimit = 3

    private static func end(of flushed: [Substring], in words: [Substring]) -> Int {
        let fallback = min(flushed.count, words.count)
        guard let last = flushed.last.map(bare) else { return 0 }
        let merged = flushed.suffix(2).map(bare).joined()
        let lowest = max(1, flushed.count - 3)
        let highest = min(words.count, flushed.count + 2)
        guard lowest <= highest else { return fallback }
        return (lowest...highest)
            .filter { [last, merged].contains(bare(words[$0 - 1])) }
            .min { abs($0 - flushed.count) < abs($1 - flushed.count) } ?? fallback
    }

    private static func bare(_ word: Substring) -> String {
        word.lowercased().trimmingCharacters(in: .punctuationCharacters)
    }

    private static func keepsCase(_ text: String) -> Bool {
        text.prefix { !$0.isWhitespace }.dropFirst().contains(where: \.isUppercase)
    }

    private mutating func begin(after before: String) {
        lead = before.last.map { $0.isWhitespace ? "" : " " } ?? ""
        let trimmed = before.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'”’)]")))
        capitalize = before.last?.isNewline == true || (trimmed.last.map { ".!?".contains($0) } ?? true)
        opened = capitalize ? "" : SpokenText.openSentence(in: before)
        onNewLine = before.last?.isNewline == true
    }

    private mutating func finishPhrase() {
        earlier = detached ? "" : earlier + typed
        if detached { polishedCount = 0 }
        reset()
    }

    private mutating func reset() {
        typed = ""
        asked = false
        trimmedMark = nil
        opened = ""
        onNewLine = false
        detached = false
        guess = []
        settled = []
        flushed = nil
    }
}
