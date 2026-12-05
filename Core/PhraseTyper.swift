import Foundation

@MainActor
protocol TypingTarget {
    var textBefore: String { get }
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

    mutating func show(_ text: String, final: Bool, in target: TypingTarget) {
        defer { if final { finishPhrase() } }
        guard !detached else { return }
        let words = text.split(separator: " ")
        if final {
            settled = words
        } else {
            let agreed = Array(zip(guess, words).prefix { $0 == $1 }.map(\.0))
            guess = words
            if agreed.count > settled.count || !words.starts(with: settled) { settled = agreed }
        }
        write(settled.joined(separator: " "), in: target)
    }

    mutating func flush(in target: TypingTarget) {
        guard !detached, !typed.isEmpty || !guess.isEmpty else { return }
        if guess.count > settled.count, guess.starts(with: settled) { settled = guess }
        write(settled.joined(separator: " "), in: target)
        detached = true
    }

    mutating func startRecording() {
        earlier = ""
        reset()
    }

    mutating func discardRecording(in target: TypingTarget) {
        let mine = earlier + (detached ? "" : typed)
        if !mine.isEmpty, target.textBefore.hasSuffix(mine) {
            for _ in mine { target.deleteBackward() }
        }
        startRecording()
    }

    private mutating func write(_ text: String, in target: TypingTarget) {
        if typed.isEmpty {
            guard !text.isEmpty else { return }
            begin(after: target.textBefore)
        }
        let wanted = text.isEmpty ? "" : lead + (capitalize ? text.prefix(1).uppercased() + text.dropFirst() : text)
        let kept = zip(typed, wanted).prefix { $0 == $1 }.count
        let stale = typed.count - kept
        guard target.textBefore.hasSuffix(typed.suffix(max(stale, 8))) else {
            detached = true
            return
        }
        for _ in 0..<stale { target.deleteBackward() }
        let fresh = String(wanted.dropFirst(kept))
        if !fresh.isEmpty { target.type(fresh) }
        typed = wanted
    }

    private mutating func begin(after before: String) {
        lead = before.last.map { $0.isWhitespace ? "" : " " } ?? ""
        let trimmed = before.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'”’)]")))
        capitalize = trimmed.last.map { ".!?".contains($0) } ?? true
    }

    private mutating func finishPhrase() {
        earlier = detached ? "" : earlier + typed
        reset()
    }

    private mutating func reset() {
        typed = ""
        detached = false
        guess = []
        settled = []
    }
}
