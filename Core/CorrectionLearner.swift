import UIKit

enum CorrectionLearner {
    struct Correction: Equatable {
        let heard: String
        let term: String

        var entry: String { heard.isEmpty ? term : "\(term) = \(heard)" }
    }

    static func corrections(typed: String, now: String, isKnownWord: (String) -> Bool = Self.isKnownWord) -> [Correction] {
        let before = tokens(typed)
        let after = tokens(now)
        guard !before.isEmpty, !after.isEmpty, before != after else { return [] }
        return hunks(before, after).compactMap { removed, added in
            guard (1...3).contains(removed.count), added.count == 1, let term = added.first, term.count >= 2 else { return nil }
            let heard = removed.joined(separator: " ")
            let squashedHeard = removed.joined().lowercased()
            guard Cleanup.editDistance(squashedHeard, term.lowercased()) <= max(2, term.count / 3) else { return nil }
            let casingChanged = heard.lowercased() == term.lowercased()
            guard looksLikeName(term, replacing: removed[0], isKnownWord: isKnownWord) else { return nil }
            let alias = !casingChanged && removed.allSatisfy { !isKnownWord($0.lowercased()) } ? heard : ""
            return Correction(heard: alias, term: term)
        }
    }

    static func isKnownWord(_ word: String) -> Bool {
        let checker = UITextChecker()
        let range = checker.rangeOfMisspelledWord(in: word, range: NSRange(location: 0, length: (word as NSString).length), startingAt: 0, wrap: false, language: "en_US")
        return range.location == NSNotFound
    }

    private static func looksLikeName(_ term: String, replacing heard: String, isKnownWord: (String) -> Bool) -> Bool {
        let hasInnerCapital = term.dropFirst().contains { $0.isUppercase }
        let hasDigit = term.contains { $0.isNumber }
        let newlyCapitalized = term.first?.isUppercase == true && heard.first?.isUppercase == false
        return hasInnerCapital || hasDigit || newlyCapitalized || !isKnownWord(term.lowercased())
    }

    private static func tokens(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map { token in
            token.trimmingCharacters(in: .punctuationCharacters.subtracting(CharacterSet(charactersIn: "+#")))
        }
        .filter { !$0.isEmpty }
    }

    private static func hunks(_ a: [String], _ b: [String]) -> [(removed: [String], added: [String])] {
        var lengths = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                lengths[i][j] = a[i] == b[j] ? lengths[i + 1][j + 1] + 1 : max(lengths[i + 1][j], lengths[i][j + 1])
            }
        }
        var result: [(removed: [String], added: [String])] = []
        var removed: [String] = []
        var added: [String] = []
        var i = 0, j = 0
        func close() {
            if !removed.isEmpty || !added.isEmpty { result.append((removed, added)) }
            removed = []
            added = []
        }
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, a[i] == b[j] {
                close()
                i += 1
                j += 1
            } else if j < b.count, i == a.count || lengths[i][j + 1] >= lengths[i + 1][j] {
                added.append(b[j])
                j += 1
            } else {
                removed.append(a[i])
                i += 1
            }
        }
        close()
        return result
    }
}

enum LearnedWords {
    static let key = "learnedWords"
    static let enabledKey = "learnFromCorrections"

    static var enabled: Bool {
        Preferences.store.object(forKey: enabledKey) as? Bool ?? true
    }

    static var entries: [String] {
        Preferences.store.stringArray(forKey: key) ?? []
    }

    static var terms: [String] {
        entries.map { TermCasing.parse($0).term }
    }

    static func learn(typed: String, now: String) {
        guard enabled else { return }
        let known = Set((Preferences.terms + Preferences.brandTerms).map { TermCasing.parse($0).term.lowercased() })
        let fresh = CorrectionLearner.corrections(typed: typed, now: now).filter { !known.contains($0.term.lowercased()) }
        guard !fresh.isEmpty else { return }
        Preferences.store.set(entries + fresh.map(\.entry), forKey: key)
        Diagnostics.log("learned \(fresh.count) word\(fresh.count == 1 ? "" : "s") from a correction")
    }

    static func forget(_ entry: String) {
        Preferences.store.set(entries.filter { $0 != entry }, forKey: key)
    }

    static func forgetAll() {
        Preferences.store.removeObject(forKey: key)
    }
}
