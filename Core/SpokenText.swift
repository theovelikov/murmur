import Foundation

enum SpokenText {
    static func format(_ text: String) -> String {
        var tokens = Token.split(text)
        tokens = removeFillers(tokens)
        tokens = collapseStutters(tokens)
        tokens = SpokenNumbers.rewrite(tokens)
        tokens = addInterjectionCommas(tokens)
        return breakLines(tokens)
    }

    static func ending(_ text: String) -> String {
        text.last.map { $0.isLetter || $0.isNumber } == true ? text + "." : text
    }

    static func continuing(_ text: String) -> String {
        let first = text.prefix { $0.isLetter || $0 == "'" }
        guard first.first?.isUppercase == true, commonWords.contains(first.lowercased()) else { return text }
        return first.lowercased() + text.dropFirst(first.count)
    }

    private static let commonWords: Set<String> = [
        "a", "an", "the", "and", "but", "or", "so", "because", "if", "when", "then", "than", "that", "this", "these", "those",
        "it", "it's", "its", "is", "was", "are", "were", "be", "been", "being", "have", "has", "had", "do", "does", "did",
        "to", "of", "in", "on", "at", "for", "with", "from", "by", "about", "like", "just", "also", "still", "really", "very",
        "we", "we're", "you", "you're", "he", "she", "they", "they're", "me", "him", "her", "us", "them", "my", "your", "our", "their",
        "not", "no", "yes", "yeah", "maybe", "what", "how", "why", "where", "who", "which", "there", "here", "some", "any", "all",
        "more", "less", "much", "many", "can", "could", "will", "would", "should", "might", "must", "need", "needs", "want", "wants",
        "get", "got", "go", "going", "make", "made", "think", "know", "see", "let", "let's", "little", "bit", "kind", "sort", "lot",
        "one", "two", "three", "too", "even", "only", "now", "again", "out", "up", "down", "over", "into", "after", "before",
    ]

    private static func breakLines(_ tokens: [Token]) -> String {
        var text = ""
        var index = 0
        var capitalize = false
        while index < tokens.count {
            let token = tokens[index]
            if token.key == "new", index + 1 < tokens.count, ["line", "paragraph"].contains(tokens[index + 1].key) {
                text = text.trimmingCharacters(in: .whitespaces) + (tokens[index + 1].key == "line" ? "\n" : "\n\n")
                capitalize = true
                index += 2
                continue
            }
            let word = capitalize ? token.lead + token.word.prefix(1).uppercased() + token.word.dropFirst() + token.tail : token.text
            text += (text.isEmpty || text.hasSuffix("\n") ? "" : " ") + word
            capitalize = false
            index += 1
        }
        return text
    }

    private static let keepsComma: Set<String> = ["said", "says", "asked", "well", "yeah", "yes", "okay", "ok", "hi", "hey", "oh", "no"]
    private static let fillers: Set<String> = ["um", "umm", "uh", "uhh", "uhhh", "uhm", "ah", "ahm", "eh", "ehm", "erm", "er", "hmm", "hm", "mm", "mmm"]

    private static func removeFillers(_ tokens: [Token]) -> [Token] {
        var kept: [Token] = []
        var capitalizeNext = false
        for (index, token) in tokens.enumerated() {
            guard fillers.contains(token.key) else {
                var token = token
                if capitalizeNext { token.word = token.word.prefix(1).uppercased() + token.word.dropFirst() }
                capitalizeNext = false
                kept.append(token)
                continue
            }
            let startsSentence = kept.last.map(\.endsSentence) ?? true
            if startsSentence { capitalizeNext = true }
            let next = tokens.dropFirst(index + 1).first { !fillers.contains($0.key) }
            if [",", ""].contains(token.tail), let last = kept.indices.last, kept[last].tail == ",", !keepsComma.contains(kept[last].key) {
                kept[last].tail = ""
            }
            if let end = token.tail.last(where: { ".?!".contains($0) }), let last = kept.indices.last, !kept[last].endsSentence,
               next.map({ $0.word.first?.isUppercase ?? true }) ?? true {
                kept[last].tail = kept[last].tail.trimmingCharacters(in: CharacterSet(charactersIn: ",;:")) + String(end)
            }
        }
        return kept
    }

    private static func collapseStutters(_ tokens: [Token]) -> [Token] {
        var kept: [Token] = []
        var index = 0
        while index < tokens.count {
            var end = index + 1
            while end < tokens.count, !tokens[end].key.isEmpty, !SpokenNumbers.isDigit(tokens[end].key), tokens[end].key == tokens[index].key { end += 1 }
            if end - index >= 3 || end - index == 2 && doubled.contains(tokens[index].key) && ["", ","].contains(tokens[index].tail) {
                var token = tokens[index]
                token.tail = tokens[end - 1].tail
                kept.append(token)
            } else {
                kept.append(contentsOf: tokens[index..<end])
            }
            index = end
        }
        return kept
    }

    private static let doubled: Set<String> = ["i", "the", "a", "an", "to", "we", "you", "it", "my", "and", "in", "on", "for", "of"]
    private static let openers: Set<String> = ["ya", "hi", "hey", "hello", "yeah", "yes", "yep", "yup", "nope", "okay", "ok", "alright", "sure"]
    private static let chained: Set<String> = ["sorry", "cool", "great", "perfect", "awesome", "thanks", "nice"]
    private static let phrases: Set<String> = ["there", "thing", "then", "enough", "way", "problem", "worries", "about", "for", "to", "that's", "if", "but", "and", "or"]
    private static let firstPerson: Set<String> = ["i", "i'm", "i'll", "i've", "i'd"]

    private static func addInterjectionCommas(_ tokens: [Token]) -> [Token] {
        var tokens = tokens
        var sentenceStart = true
        var chain = false
        for index in tokens.indices {
            let key = tokens[index].key
            let interjects = openers.contains(key) && (sentenceStart || chain) || chained.contains(key) && chain
            sentenceStart = tokens[index].endsSentence
            if interjects, key == "ya" { tokens[index].word = tokens[index].word.first == "Y" ? "Yeah" : "yeah" }
            guard interjects, index + 1 < tokens.count else {
                chain = false
                continue
            }
            guard tokens[index].tail.isEmpty else {
                chain = tokens[index].tail == ","
                continue
            }
            let next = tokens[index + 1]
            let nextInterjects = openers.contains(next.key) || chained.contains(next.key)
            let looksLikeName = next.word.first?.isUppercase == true && !firstPerson.contains(next.key)
            chain = false
            if phrases.contains(next.key) || looksLikeName && !nextInterjects { continue }
            tokens[index].tail = ","
            if nextInterjects {
                tokens[index + 1].word = tokens[index + 1].word.lowercased()
                chain = true
            }
        }
        return tokens
    }
}

struct Token {
    var lead: String
    var word: String
    var tail: String

    var text: String { lead + word + tail }
    var key: String { word.lowercased() }
    var endsSentence: Bool { tail.contains { ".?!".contains($0) } }

    private static let leading = CharacterSet(charactersIn: "\"“‘([")
    private static let trailing = CharacterSet(charactersIn: ".,!?;:\"”’)]…")

    static func split(_ text: String) -> [Token] {
        text.split(whereSeparator: \.isWhitespace).map { piece in
            let scalars = Array(String(piece).unicodeScalars)
            let start = scalars.firstIndex { !leading.contains($0) } ?? scalars.count
            let end = scalars[start...].lastIndex { !trailing.contains($0) }.map { $0 + 1 } ?? start
            func string(_ range: Range<Int>) -> String {
                String(String.UnicodeScalarView(scalars[range]))
            }
            return Token(lead: string(0..<start), word: string(start..<end), tail: string(end..<scalars.count))
        }
    }
}

enum SpokenNumbers {
    private static let units = ["zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9]
    private static let teens = ["ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19]
    private static let tens = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
    private static let scales = ["hundred": 100, "thousand": 1_000, "million": 1_000_000, "billion": 1_000_000_000]
    private static let ordinals = [
        "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9,
        "tenth": 10, "eleventh": 11, "twelfth": 12, "thirteenth": 13, "fourteenth": 14, "fifteenth": 15, "sixteenth": 16,
        "seventeenth": 17, "eighteenth": 18, "nineteenth": 19, "twentieth": 20, "thirtieth": 30, "fortieth": 40,
        "fiftieth": 50, "sixtieth": 60, "seventieth": 70, "eightieth": 80, "ninetieth": 90, "hundredth": 100, "thousandth": 1_000,
    ]

    private static let numerals = Dictionary(uniqueKeysWithValues: units.map { ("\($0.value)", $0.key) } + teens.map { ("\($0.value)", $0.key) } + tens.map { ("\($0.value)", $0.key) })

    private static func spelled(_ key: String) -> String {
        numerals[key] ?? key
    }

    static func isDigit(_ word: String) -> Bool { units[word] != nil || word == "oh" }
    private static func isCardinal(_ word: String) -> Bool { units[word] != nil || teens[word] != nil || tens[word] != nil || scales[word] != nil }

    static func rewrite(_ tokens: [Token]) -> [Token] {
        let tokens = splitHyphens(tokens)
        var out: [Token] = []
        var index = 0
        while index < tokens.count {
            if let (token, used) = phoneNumber(tokens, from: index) ?? number(tokens, from: index, after: out.last) ?? clockNumeral(tokens, from: index, after: out.last) ?? numeral(tokens, from: index) {
                out.append(token)
                index += used
            } else {
                out.append(tokens[index])
                index += 1
            }
        }
        return out
    }

    private static func splitHyphens(_ tokens: [Token]) -> [Token] {
        var tokens = tokens
        for index in tokens.indices.dropLast().reversed() where tokens[index].key == "per" && tokens[index].tail.isEmpty && tokens[index + 1].key == "cent" {
            tokens[index].word = "percent"
            tokens[index].tail = tokens[index + 1].tail
            tokens.remove(at: index + 1)
        }
        return tokens.flatMap { token -> [Token] in
            let parts = token.key.split(separator: "-").map(String.init)
            guard parts.count > 1, parts.allSatisfy({ isCardinal($0) || ordinals[$0] != nil }) else { return [token] }
            return parts.enumerated().map { offset, part in
                Token(lead: offset == 0 ? token.lead : "", word: part, tail: offset == parts.count - 1 ? token.tail : "")
            }
        }
    }

    private static func numeral(_ tokens: [Token], from start: Int) -> (Token, Int)? {
        guard start + 1 < tokens.count, tokens[start].tail.isEmpty, Double(tokens[start].word.replacingOccurrences(of: ",", with: "")) != nil,
              let text = decorate(tokens[start].word, tokens[start + 1].key)
        else { return nil }
        return (Token(lead: tokens[start].lead, word: text, tail: tokens[start + 1].tail), 2)
    }

    private static func clockNumeral(_ tokens: [Token], from start: Int, after previous: Token?) -> (Token, Int)? {
        let token = tokens[start]
        guard token.tail.isEmpty, (1...4).contains(token.word.count), token.word.allSatisfy(\.isASCII), token.word.allSatisfy(\.isNumber), let value = Int(token.word) else { return nil }
        let (high, low) = token.word.count <= 2 ? (value, 0) : (value / 100, value % 100)
        guard (1...12).contains(high), low < 60 else { return nil }
        let after = tokens[(start + 1)...].prefix(3).map { $0.key.replacingOccurrences(of: ".", with: "") }
        let time = token.word.count <= 2 ? "\(high)" : String(format: "%d:%02d", high, low)
        if let unit = after.first, ["am", "pm"].contains(unit) {
            return (Token(lead: token.lead, word: time + " " + unit.uppercased(), tail: clockTail(tokens[start + 1].tail)), 2)
        }
        let partOfDay = after.count == 3 && after[0] == "in" && after[1] == "the" && ["morning", "afternoon", "evening"].contains(after[2])
            || after.first == "tonight"
        guard token.word.count >= 3, previous?.key == "at", partOfDay else { return nil }
        return (Token(lead: token.lead, word: time, tail: ""), 1)
    }

    private static func phoneNumber(_ tokens: [Token], from start: Int) -> (Token, Int)? {
        var end = start
        while end < tokens.count, isDigit(tokens[end].key), end == start || ["", ","].contains(tokens[end - 1].tail) { end += 1 }
        let run = tokens[start..<end]
        guard run.count >= 7, run.dropLast().contains(where: { $0.tail == "," }), tokens[start].key != "oh" else { return nil }
        let digits = run.map { String(units[$0.key] ?? 0) }.joined()
        let tail = tokens[end - 1].tail == "," ? "," : tokens[end - 1].tail
        return (Token(lead: tokens[start].lead, word: grouped(digits), tail: tail), run.count)
    }

    private static func number(_ tokens: [Token], from start: Int, after previous: Token?) -> (Token, Int)? {
        var words: [String] = []
        var end = start
        while end < tokens.count {
            let word = spelled(tokens[end].key)
            let next = end + 1 < tokens.count ? spelled(tokens[end + 1].key) : ""
            let joins: Bool
            if words.isEmpty {
                joins = isCardinal(word) && scales[word] == nil || ["a", "an"].contains(word) && ["hundred", "thousand"].contains(next) || (ordinals[word] ?? 0) >= 10
            } else if !tokens[end - 1].tail.isEmpty {
                joins = false
            } else if word == "and" {
                joins = ["hundred", "thousand"].contains(words.last!) && (units[next] != nil || teens[next] != nil || tens[next] != nil)
            } else if word == "oh" || word == "o" {
                joins = units[next] != nil
            } else if word == "point" {
                joins = !words.contains("point") && isDigit(next)
            } else {
                joins = isCardinal(word) || ordinals[word] != nil
            }
            guard joins else { break }
            words.append(word == "o" ? "oh" : word)
            end += 1
            if ordinals[word] != nil { break }
        }
        let unit = !words.isEmpty && tokens[end - 1].tail.isEmpty && end < tokens.count ? tokens[end].key.replacingOccurrences(of: ".", with: "") : ""
        let clock = ["am", "pm"].contains(unit)
        guard !words.isEmpty, let reading = read(words, clock: clock) else { return nil }
        var text: String
        var consumesUnit = true
        switch reading {
        case .small(let value):
            if clock, (1...12).contains(value) {
                text = "\(value) \(unit.uppercased())"
            } else if let decorated = decorate("\(value)", unit) {
                text = decorated
            } else {
                return nil
            }
        case .pair(let high, let low, let spokenZero):
            let time = (1...12).contains(high) && low < 60
            if time, clock {
                text = String(format: "%d:%02d ", high, low) + unit.uppercased()
            } else if time, previous?.key == "at", low >= 10 || spokenZero, decorate("\(high * 100 + low)", unit) == nil {
                text = String(format: "%d:%02d", high, low)
                consumesUnit = false
            } else {
                text = decorate("\(high * 100 + low)", unit) ?? "\(high * 100 + low)"
                consumesUnit = text != "\(high * 100 + low)"
            }
        case .value(let value):
            text = decorate(value, unit) ?? value
            consumesUnit = text != value
        }
        let last = consumesUnit ? end : end - 1
        return (Token(lead: tokens[start].lead, word: text, tail: clock && consumesUnit ? clockTail(tokens[last].tail) : tokens[last].tail), last + 1 - start)
    }

    private static func clockTail(_ tail: String) -> String {
        tail.count > 1 && tail.hasPrefix(".") ? String(tail.dropFirst()) : tail
    }

    private static func decorate(_ text: String, _ unit: String) -> String? {
        switch unit {
        case "percent": text + "%"
        case "dollars", "dollar", "bucks": "$" + text
        default: nil
        }
    }


    private enum Reading {
        case small(Int)
        case pair(Int, Int, spokenZero: Bool)
        case value(String)
    }

    private static func read(_ words: [String], clock: Bool) -> Reading? {
        if let point = words.firstIndex(of: "point") {
            var fraction = Array(words[(point + 1)...])
            let scale = ["million", "billion"].contains(fraction.last ?? "") ? " " + fraction.removeLast() : ""
            let whole = point == 0 ? 0 : cardinal(Array(words[..<point]))
            guard let whole, !fraction.isEmpty, fraction.allSatisfy(isDigit) else { return nil }
            return .value("\(whole)." + fraction.map { String(units[$0] ?? 0) }.joined() + scale)
        }
        if let last = words.last, let ordinal = ordinals[last] {
            let rest = Array(words.dropLast())
            if rest.isEmpty { return ordinal >= 10 ? .value("\(ordinal)" + suffix(ordinal)) : nil }
            guard ordinal < 100, let base = cardinal(rest), base % 10 == 0 else { return nil }
            return .value("\(base + ordinal)" + suffix(base + ordinal))
        }
        if words.count >= 3, words.allSatisfy(isDigit), words[0] != "oh", !(clock && words.count == 3 && words[1] == "oh") {
            return .value(grouped(words.map { String(units[$0] ?? 0) }.joined()))
        }
        let numeric = words.map { $0 == "a" || $0 == "an" ? "one" : $0 }
        if let value = cardinal(numeric) {
            guard value >= 10 || numeric.count > 1 else { return .small(value) }
            if let scale = numeric.last, ["million", "billion"].contains(scale), let multiplier = cardinal(Array(numeric.dropLast())) {
                return .value("\(multiplier) \(scale)")
            }
            return .value(written(value, words: numeric))
        }
        for split in 1..<words.count {
            guard let high = cardinal(Array(words[..<split])), (1...99).contains(high) else { continue }
            let rest = Array(words[split...])
            if rest.count == 2, rest[0] == "oh", let low = units[rest[1]] { return .pair(high, low, spokenZero: true) }
            if let low = cardinal(rest), (10...99).contains(low) { return .pair(high, low, spokenZero: false) }
        }
        return nil
    }

    private static func cardinal(_ words: [String]) -> Int? {
        enum Last { case none, unit, teen, tens, hundred, scale }
        var total = 0
        var current = 0
        var last = Last.none
        var smallestScale = Int.max
        for word in words {
            if word == "and" {
                guard last == .hundred || last == .scale else { return nil }
                continue
            }
            if let value = units[word] {
                guard [.none, .tens, .hundred, .scale].contains(last) else { return nil }
                current += value
                last = .unit
            } else if let value = teens[word] {
                guard [.none, .hundred, .scale].contains(last) else { return nil }
                current += value
                last = .teen
            } else if let value = tens[word] {
                guard [.none, .hundred, .scale].contains(last) else { return nil }
                current += value
                last = .tens
            } else if word == "hundred" {
                guard [.unit, .teen].contains(last), (1...99).contains(current) else { return nil }
                current *= 100
                last = .hundred
            } else if let scale = scales[word] {
                guard current > 0, scale < smallestScale else { return nil }
                total += current * scale
                current = 0
                smallestScale = scale
                last = .scale
            } else {
                return nil
            }
        }
        guard last != .none else { return nil }
        return total + current
    }

    private static func written(_ value: Int, words: [String]) -> String {
        let year = words.starts(with: ["two", "thousand"]) && value < 2_100
        guard value >= 10_000 || value >= 1_000 && words.contains("thousand") && !year else { return "\(value)" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "en_US")
        return formatter.string(from: value as NSNumber) ?? "\(value)"
    }

    private static func grouped(_ digits: String) -> String {
        let characters = Array(digits)
        switch characters.count {
        case 7: return String(characters[0..<3]) + "-" + String(characters[3...])
        case 10: return String(characters[0..<3]) + "-" + String(characters[3..<6]) + "-" + String(characters[6...])
        default: return digits
        }
    }

    private static func suffix(_ value: Int) -> String {
        if (11...13).contains(value % 100) { return "th" }
        switch value % 10 {
        case 1: return "st"
        case 2: return "nd"
        case 3: return "rd"
        default: return "th"
        }
    }
}
