import Foundation

enum SpokenText {
    static func format(_ text: String) -> String {
        var tokens = untitle(WebAddress.www(Token.split(text)))
        tokens = respell(spokenPunctuation(tokens))
        tokens = removeHedges(tokens)
        tokens = removeFillers(tokens)
        tokens = collapseStutters(tokens)
        tokens = soundAlikes(tidyCommas(addresses(SpokenNumbers.rewrite(tokens))))
        tokens = applyCorrections(tokens)
        tokens = WebAddress.join(tokens)
        tokens = addInterjectionCommas(tokens)
        tokens = markQuestions(splitSplices(commaAfterSteps(splitSteps(tokens))))
        return breakLines(tokens)
    }

    private static let steps: Set<String> = ["second", "third", "fourth", "fifth", "finally", "lastly"]
    private static let notSteps: Set<String> = ["time", "thing", "things", "day", "place", "one", "of", "person", "step", "and", "off", "hand", "half", "floor", "grade", "week", "year", "round", "class", "date", "base", "line", "name", "aid", "come", "or"]
    private static let weekdays: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    private static let subordinators: Set<String> = ["if", "when", "while", "because", "since", "before", "after", "once", "unless", "as", "whenever", "so", "and", "but", "hey", "hi", "hello", "okay", "ok", "yeah", "sorry", "please"]
    private static let subjects: Set<String> = ["you", "we", "i", "they", "he", "she", "it"]

    private static func commaAfterSteps(_ tokens: [Token]) -> [Token] {
        var tokens = tokens
        for index in tokens.indices.dropLast() {
            let opens = index == 0 || tokens[index - 1].endsSentence
            if opens, steps.union(["first"]).contains(tokens[index].key), tokens[index].tail.isEmpty, !notSteps.contains(tokens[index + 1].key), tokens[index + 1].key.first?.isLetter == true {
                tokens[index].tail = ","
            }
            if weekdays.contains(tokens[index].key), tokens[index].tail.isEmpty, SpokenNumbers.isMonth(tokens[index + 1].key) {
                tokens[index].tail = ","
            }
        }
        return tokens
    }

    private static let spokenCommands: Set<String> = ["new", "line", "paragraph", "bullet", "point"]

    private static func untitle(_ tokens: [Token]) -> [Token] {
        let words = tokens.indices.dropFirst().filter { index in
            let word = tokens[index].word
            let key = tokens[index].key
            return word.count > 1 && word.first?.isLetter == true && !word.dropFirst().contains(where: \.isUppercase)
                && !firstPerson.contains(key) && !spokenCommands.contains(key) && !weekdays.contains(key) && !SpokenNumbers.isMonth(key)
        }
        let titled = words.filter { tokens[$0].word.first?.isUppercase == true }
        guard words.count >= 6, titled.count * 4 >= words.count * 3 else { return tokens }
        var tokens = tokens
        for index in titled where index > 0 && !tokens[index - 1].endsSentence {
            tokens[index].word = tokens[index].word.lowercased()
        }
        return tokens
    }

    private static let streetKinds: Set<String> = ["street", "avenue", "lane", "road", "drive", "boulevard", "court", "place", "terrace", "way", "parkway", "highway"]
    private static let unitLabels: Set<String> = ["apartment", "suite", "unit", "extension"]
    private static let streetOrdinals: Set<String> = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"]

    private static func namedStreet(_ token: Token) -> Bool {
        streetKinds.contains(token.key) && token.word.first?.isUppercase == true
    }

    private static func addresses(_ tokens: [Token]) -> [Token] {
        var tokens = tokens
        for index in tokens.indices {
            if namedStreet(tokens[index]), index > 0, streetOrdinals.contains(tokens[index - 1].key) {
                tokens[index - 1].word = tokens[index - 1].word.prefix(1).uppercased() + tokens[index - 1].word.dropFirst()
            }
            if namedStreet(tokens[index]), tokens[index].tail == ",", index + 2 < tokens.count, tokens[index + 1].key == "and",
               tokens[index + 2].word.first?.isUppercase == true, tokens[(index + 2)..<min(index + 6, tokens.count)].contains(where: namedStreet) {
                tokens[index].tail = ""
            }
            if index > 0, unitLabels.contains(tokens[index].key), !tokens[index - 1].endsSentence, index + 1 < tokens.count, tokens[index + 1].word.first?.isNumber == true {
                tokens[index].word = tokens[index].key
            }
            guard tokens[index].word.first?.isNumber == true,
                  let kind = (index + 2..<max(index + 2, min(index + 5, tokens.count))).first(where: { streetKinds.contains(tokens[$0].key) }),
                  (index + 1..<kind).allSatisfy({ tokens[$0].tail.isEmpty && tokens[$0].word.allSatisfy(\.isLetter) && !commonWords.contains(tokens[$0].key) && !SpokenNumbers.isQuantity(tokens[$0].key) })
            else { continue }
            if tokens[index].tail == "," { tokens[index].tail = "" }
            for name in index + 1...kind { tokens[name].word = tokens[name].word.prefix(1).uppercased() + tokens[name].word.dropFirst() }
        }
        return tokens
    }

    private static let linkingVerbs: Set<String> = ["is", "are", "was", "were", "isn't", "aren't", "wasn't", "weren't"]
    private static let plurals = [
        "inch": "inches", "foot": "feet", "mile": "miles", "meter": "meters", "kilometer": "kilometers", "centimeter": "centimeters",
        "pound": "pounds", "degree": "degrees", "minute": "minutes", "hour": "hours", "ounce": "ounces", "cup": "cups",
    ]

    private static func soundAlikes(_ tokens: [Token]) -> [Token] {
        var out: [Token] = []
        for (index, token) in tokens.enumerated() {
            var token = token
            let next = index + 1 < tokens.count ? tokens[index + 1] : nil
            let previous = out.last
            let numbered = next?.word.first?.isNumber == true
            if token.key == "sweet", numbered, next?.key != "16", previous.map({ !$0.endsSentence }) == true {
                token.word = "suite"
            }
            if token.key == "their", token.endsSentence || next.map({ linkingVerbs.contains($0.key) }) ?? true {
                token.word = token.word.first == "T" ? "There" : "there"
            }
            if token.key == "route", ["project", "repo", "repository"].contains(previous?.key ?? "") || ["directory", "folder", "cause", "causes"].contains(next?.key ?? "") {
                token.word = "root"
            }
            if let plural = plurals[token.key], let amount = previous.flatMap({ Double($0.word) }), amount != 1, previous?.tail.isEmpty == true, token.endsSentence || token.tail == "," || next == nil {
                token.word = plural
            }
            if token.key == "out", previous?.key == "check", previous?.tail.isEmpty == true, out.count >= 2,
               ["is", "the", "at", "before", "after", "until", "by"].contains(out[out.count - 2].key), ["at", "is", "time", "was", "by", "ends", "line"].contains(next?.key ?? "") {
                out[out.count - 1].word += "out"
                out[out.count - 1].tail = token.tail
                continue
            }
            out.append(token)
        }
        return out
    }

    private static let tools: Set<String> = ["npm", "git", "pip", "brew", "yarn", "pnpm", "cargo", "docker"]
    private static let toolCommands: Set<String> = ["install", "run", "start", "test", "init", "push", "pull", "commit", "add", "clone", "build", "status", "checkout", "update"]
    private static let freshCapitals: Set<String> = ["Let", "Let's", "Please", "Thanks"]

    private static func tidyCommas(_ tokens: [Token]) -> [Token] {
        var tokens = tokens
        var start = 0
        for index in tokens.indices.dropLast() {
            let next = tokens[index + 1]
            if tools.contains(tokens[index].key), tokens[index].tail == ",", toolCommands.contains(next.key) { tokens[index].tail = "" }
            if index > 0, ["tell", "ask", "remind"].contains(tokens[index - 1].key), tokens[index].word.first?.isUppercase == true, tokens[index].tail == ",", subjects.contains(next.key) {
                tokens[index].tail = ""
            }
            if index >= start + 2, tokens[index].tail.isEmpty, freshCapitals.contains(next.word) { tokens[index].tail = "." }
            if tokens[index].endsSentence { start = index + 1 }
        }
        return tokens
    }

    private static let nonClauseStarts: Set<String> = [
        "if", "when", "while", "because", "since", "before", "after", "once", "unless", "as", "whenever",
        "although", "though", "even", "whereas", "whether", "whatever", "whoever", "wherever",
        "so", "and", "but", "or", "yet", "nor",
        "in", "on", "at", "by", "for", "from", "with", "without", "to", "of", "into", "over", "under",
        "during", "until", "through", "between", "around", "near", "despite", "besides", "beyond",
        "within", "about", "like", "unlike", "per", "via", "except", "plus",
        "hey", "hi", "hello", "okay", "ok", "yeah", "yes", "no", "yep", "nope", "sorry", "please",
        "thanks", "thank", "well", "now", "actually", "honestly", "basically", "literally", "frankly",
        "fortunately", "unfortunately", "personally", "obviously", "clearly", "naturally", "luckily",
        "sadly", "hopefully", "eventually", "finally", "first", "second", "third", "fourth", "fifth",
        "next", "then", "still", "also", "however", "meanwhile", "otherwise", "therefore",
        "furthermore", "moreover", "instead", "anyway", "all",
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    ]
    private static let subjectContractions: Set<String> = [
        "i'll", "i'm", "i've", "i'd", "we'll", "we're", "we've", "we'd",
        "you'll", "you're", "you've", "you'd", "they'll", "they're", "they've", "they'd",
        "he'll", "he's", "he'd", "she'll", "she's", "she'd", "it'll", "it's", "it'd",
        "there's", "that's",
    ]
    private static let clauseAuxiliaries: Set<String> = [
        "can", "can't", "could", "couldn't", "will", "won't", "would", "wouldn't",
        "should", "shouldn't", "might", "must", "do", "don't", "does", "doesn't", "did", "didn't",
        "have", "haven't", "has", "hasn't", "had", "hadn't",
        "am", "is", "isn't", "are", "aren't", "was", "wasn't", "were", "weren't",
        "need", "needs", "needed", "want", "wants", "wanted", "just", "still", "already", "never", "always",
    ]
    private static let reportingVerbs: Set<String> = [
        "said", "says", "say", "asked", "asks", "ask", "replied", "added", "wrote", "texted",
        "thought", "think", "thinks", "guess", "hope", "believe", "know", "mean", "means", "meant",
        "told", "tell", "whispered", "yelled", "shouted", "noted", "explained", "claimed", "stated",
    ]

    private static func startsDeclarativeClause(_ tokens: [Token], at index: Int) -> Bool {
        guard index + 1 < tokens.count else { return false }
        let key = tokens[index].key
        if subjectContractions.contains(key) { return true }
        return subjects.union(["there"]).contains(key) && clauseAuxiliaries.contains(tokens[index + 1].key)
    }

    private static func splitSplices(_ tokens: [Token]) -> [Token] {
        var tokens = tokens
        var start = 0
        var inQuote = false
        for index in tokens.indices {
            if tokens[index].lead.contains("\"") { inQuote = true }
            let bare = index > 0 && tokens[index - 1].tail.isEmpty && ["would", "could", "can", "will", "do", "did", "should"].contains(tokens[index].key)
                && !whWords.union(askers).contains(tokens[start].key) && !whWords.contains(tokens[index - 1].key)
            let isQuestionSplice = index > start + 2 && index + 1 < tokens.count && (tokens[index - 1].tail == "," || bare)
                && askers.contains(tokens[index].key) && tokens[index].key != "any"
                && subjects.contains(tokens[index + 1].key) && !subordinators.contains(tokens[start].key)
                && tokens[index...].first(where: \.endsSentence)?.tail.hasSuffix("?") == true
            let leftOpener = tokens[start].key
            let leftHasComma = tokens[start..<(max(start, index - 1))].contains { $0.tail == "," }
            let isDeclarativeSplice = !inQuote && index > start + 2 && tokens[index - 1].tail == ","
                && tokens[start].word.first?.isUppercase == true && !leftHasComma
                && !tokens[max(start, index - 2)..<index].contains { reportingVerbs.contains($0.key) }
                && !nonClauseStarts.contains(leftOpener) && !SpokenNumbers.isMonth(leftOpener)
                && !leftOpener.hasSuffix("ing") && !leftOpener.hasSuffix("ly") && !whWords.contains(leftOpener)
                && startsDeclarativeClause(tokens, at: index)
            if isQuestionSplice || isDeclarativeSplice {
                tokens[index - 1].tail = "."
                tokens[index].word = tokens[index].word.prefix(1).uppercased() + tokens[index].word.dropFirst()
                start = index
            }
            if tokens[index].tail.contains("\"") { inQuote = false }
            if tokens[index].endsSentence { start = index + 1 }
        }
        return tokens
    }

    private static func splitSteps(_ tokens: [Token]) -> [Token] {
        guard let first = tokens.firstIndex(where: { $0.key == "first" }), first == 0 || tokens[first - 1].endsSentence, first + 1 < tokens.count,
              !["time", "thing", "things", "day", "place", "one", "of", "person", "step", "and"].contains(tokens[first + 1].key)
        else { return tokens }
        let found = tokens.indices.dropFirst(first + 2).filter { steps.contains(tokens[$0].key) && (tokens[$0 - 1].tail == "," || tokens[$0 - 1].endsSentence) }
        guard !found.isEmpty else { return tokens }
        var tokens = tokens
        if tokens[first].tail.isEmpty { tokens[first].tail = "," }
        for index in found {
            if tokens[index - 1].tail == "," { tokens[index - 1].tail = "." }
            tokens[index].word = tokens[index].word.prefix(1).uppercased() + tokens[index].word.dropFirst()
            if tokens[index].tail.isEmpty { tokens[index].tail = "," }
        }
        return tokens
    }

    private static let askers: Set<String> = ["are", "is", "can", "could", "would", "will", "do", "does", "did", "should", "have", "has", "was", "were", "shall", "may", "any"]
    private static let notAsked: Set<String> = ["be", "been", "not", "have", "do", "it's", "that's", "therefore", "however", "also", "only", "still", "always", "never", "often", "already"]
    private static let pluralSubjects: Set<String> = ["you", "we", "i", "they", "y'all", "anyone", "anybody"]
    private static let maySubjects: Set<String> = ["i", "we", "you", "one"]
    private static let nameVerbs: Set<String> = ["is", "was", "has", "had", "did", "said", "told", "called", "went", "came", "got", "made", "took", "wants", "needs", "likes", "thinks", "knows", "works", "lives"]
    private static let leadIns: Set<String> = ["wait", "so", "oh", "okay", "ok", "and", "but", "hey", "also"]
    private static let whWords: Set<String> = ["what", "where", "when", "why", "how", "who", "which", "whose", "that", "if", "whether"]

    static func asks(_ words: [String]) -> Bool {
        let words = leadIns.contains(words.first ?? "") ? Array(words.dropFirst()) : words
        guard words.count >= 3, let first = words.first, askers.contains(first) else { return false }
        switch first {
        case "any": return words[1] == "chance"
        case "do", "have": return pluralSubjects.contains(words[1])
        case "may": return maySubjects.contains(words[1])
        case "will": return !notAsked.contains(words[1]) && !nameVerbs.contains(words[1])
        default: return !notAsked.contains(words[1])
        }
    }

    private static func markQuestions(_ tokens: [Token]) -> [Token] {
        var tokens = tokens
        var start = 0
        for index in tokens.indices where tokens[index].endsSentence {
            if tokens[index].tail.hasSuffix(".") {
                let sentence = Array(tokens[start...index])
                let afterIntro = sentence.firstIndex { $0.tail == "," }.flatMap { comma -> [String]? in
                    guard comma > 0, comma + 3 < sentence.count,
                          subordinators.contains(sentence[0].key) || nonClauseStarts.contains(sentence[0].key)
                    else { return nil }
                    return sentence[(comma + 1)...].map(\.key)
                }
                if asks(sentence.map(\.key)) || afterIntro.map(asks) == true {
                    tokens[index].tail = String(tokens[index].tail.dropLast()) + "?"
                }
            }
            start = index + 1
        }
        return tokens
    }

    private static let titles = ["doctor": "Dr.", "mister": "Mr.", "missus": "Mrs."]
    private static let american = [
        "labour": "labor", "colour": "color", "favourite": "favorite", "centimetres": "centimeters", "metres": "meters",
        "kilometres": "kilometers", "litres": "liters", "organise": "organize", "realise": "realize", "apologise": "apologize",
        "cancelled": "canceled", "travelling": "traveling", "grey": "gray", "behaviour": "behavior", "neighbour": "neighbor",
    ]

    private static func respell(_ tokens: [Token]) -> [Token] {
        var out: [Token] = []
        var index = 0
        while index < tokens.count {
            var token = tokens[index]
            let next = index + 1 < tokens.count ? tokens[index + 1] : nil
            let capital = token.word.first?.isUppercase == true
            if token.key == "ok" { token.word = capital ? "Okay" : "okay" }
            if token.key == "yeh" { token.word = capital ? "Yeah" : "yeah" }
            if token.key == "fourty" { token.word = capital ? "Forty" : "forty" }
            if let american = american[token.key] { token.word = capital ? american.prefix(1).uppercased() + american.dropFirst() : american }
            if let next, ["quarters", "thirds"].contains(next.key), token.tail.isEmpty, ["two", "three"].contains(token.key) {
                out.append(Token(lead: token.lead, word: token.word + "-" + next.word, tail: next.tail))
                index += 2
                continue
            }
            if token.key == "re", token.tail.isEmpty, let next, next.key.count > 2, next.key.allSatisfy(\.isLetter) {
                out.append(Token(lead: token.lead, word: token.word + next.key, tail: next.tail))
                index += 2
                continue
            }
            if let title = titles[token.key], [",", ""].contains(token.tail), let next, next.word.first?.isUppercase == true, out.last.map({ !$0.endsSentence }) ?? false {
                token.word = title
                token.tail = ""
            }
            out.append(token)
            index += 1
        }
        return out
    }

    private static func stripped(_ tail: String) -> String {
        tail.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?"))
    }

    private static func spokenPunctuation(_ tokens: [Token]) -> [Token] {
        var out: [Token] = []
        var index = 0
        var quoteNext = false
        while index < tokens.count {
            let token = tokens[index]
            let next = index + 1 < tokens.count ? tokens[index + 1].key : ""
            let mark: String? = switch (token.key, next) {
            case ("exclamation", "point"), ("exclamation", "mark"): "!"
            case ("question", "mark"): "?"
            default: nil
            }
            if let mark, token.lead.isEmpty, let last = out.indices.last {
                out[last].tail = stripped(out[last].tail) + mark
                index += 2
                continue
            }
            if token.key == "open", ["quote", "quotes"].contains(next), let last = out.indices.last {
                if out[last].tail.isEmpty || out[last].tail == "." { out[last].tail = "," }
                quoteNext = true
                index += 2
                continue
            }
            if token.key == "close", ["quote", "quotes"].contains(next), let last = out.indices.last {
                let closing = tokens[index + 1].tail
                let end = out[last].tail.last(where: { ".?!".contains($0) }) ?? closing.last(where: { ".?!".contains($0) })
                out[last].tail = end.map(String.init) ?? (index + 2 == tokens.count ? "." : "")
                out[last].tail += "\"" + stripped(closing)
                index += 2
                continue
            }
            var kept = token
            if quoteNext {
                kept.lead = "\"" + kept.lead
                kept.word = kept.word.prefix(1).uppercased() + kept.word.dropFirst()
                quoteNext = false
            }
            out.append(kept)
            index += 1
        }
        return out
    }

    private static func removeHedges(_ tokens: [Token]) -> [Token] {
        var kept: [Token] = []
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            let afterComma = kept.last.map { $0.tail == "," && !keepsComma.contains($0.key) } == true
            let hedged = token.key == "like" && token.tail.isEmpty && index + 1 < tokens.count && ["actually", "literally", "totally", "basically", "honestly"].contains(tokens[index + 1].key)
            if hedged {
                index += 1
                continue
            }
            let length = token.key == "like" && token.tail == "," ? 1
                : token.key == "you" && index + 1 < tokens.count && tokens[index + 1].key == "know" && tokens[index + 1].tail == "," ? 2
                : 0
            if afterComma, length > 0 {
                kept[kept.count - 1].tail = ""
                index += length
                continue
            }
            kept.append(token)
            index += 1
        }
        return kept
    }

    private static let correctionWords: Set<String> = ["no", "sorry", "actually", "wait"]

    private static func applyCorrections(_ tokens: [Token]) -> [Token] {
        var tokens = tokens
        var index = 1
        while index < tokens.count {
            guard let (start, explicit) = correctionStart(tokens, at: index), explicit || tokens[index - 1].tail == "," || tokens[index - 1].tail.isEmpty && correctionWords.contains(tokens[index].key) else {
                index += 1
                continue
            }
            let end = tokens[start...].firstIndex(where: \.endsSentence).map { $0 + 1 } ?? tokens.count
            let replacement = Array(tokens[start..<end])
            let sentence = tokens[..<(index - 1)].lastIndex(where: \.endsSentence).map { $0 + 1 } ?? 0
            guard !replacement.isEmpty, replacement.count <= (explicit ? 4 : 2),
                  let anchor = (max(sentence, index - 7)..<index).reversed().first(where: { corrects(tokens[$0], with: replacement[0], startsSentence: $0 == sentence) })
            else {
                index += 1
                continue
            }
            var fixed = replacement
            let said = (anchor..<index).last { !correctionWords.contains(tokens[$0].key) }.map { $0 + 1 } ?? index
            var rest = Array(tokens[min(anchor + replacement.count, said)..<said])
            if rest.isEmpty {
                fixed[fixed.count - 1].tail = replacement.last!.tail
            } else {
                rest[rest.count - 1].tail = replacement.last!.tail
                fixed[fixed.count - 1].tail = ""
            }
            if anchor == sentence { fixed[0].word = fixed[0].word.prefix(1).uppercased() + fixed[0].word.dropFirst() }
            fixed[0].lead = tokens[anchor].lead
            tokens.replaceSubrange(anchor..<end, with: fixed + rest)
            index = anchor + 1
        }
        return tokens
    }

    private static func correctionStart(_ tokens: [Token], at index: Int) -> (Int, Bool)? {
        var cursor = index
        var explicit = false
        while cursor < tokens.count {
            let key = tokens[cursor].key
            let next = cursor + 1 < tokens.count ? tokens[cursor + 1].key : ""
            if correctionWords.contains(key), [",", "", "."].contains(tokens[cursor].tail) {
                cursor += 1
            } else if (key, next) == ("i", "mean") || (key, next) == ("make", "that") {
                explicit = true
                cursor += 2
                break
            } else {
                break
            }
        }
        let bare = tokens[index..<cursor].allSatisfy { $0.tail != "." }
        guard cursor > index, cursor < tokens.count, explicit || bare && tokens[index - 1].tail != "." else { return nil }
        return (cursor, explicit)
    }

    private static func corrects(_ old: Token, with new: Token, startsSentence: Bool) -> Bool {
        if old.key == new.key { return !old.key.isEmpty }
        if SpokenNumbers.isQuantity(old.key), SpokenNumbers.isQuantity(new.key) { return true }
        return !startsSentence && old.word.first?.isUppercase == true && new.word.first?.isUppercase == true && !SpokenNumbers.isQuantity(new.key)
    }

    static func ending(_ text: String) -> String {
        let text = text.hasSuffix(",") ? String(text.dropLast()) : text
        let line = text.split(separator: "\n").last.map(String.init) ?? ""
        guard !line.hasPrefix("- "), text.last.map({ $0.isLetter || $0.isNumber }) == true else { return text }
        let sentence = line.split(whereSeparator: { ".?!".contains($0) }).last.map(String.init) ?? line
        return text + (asks(Token.split(sentence).map(\.key)) ? "?" : ".")
    }

    private static let freshStarts: Set<String> = ["please", "thanks", "thank", "let", "let's", "okay", "ok", "also", "hey", "second", "third", "fourth", "fifth", "next", "finally", "lastly", "no", "yes", "yeah", "nope", "yep", "wait", "sorry", "well", "oh"]
    private static let questionContinuers: Set<String> = [
        "to", "for", "with", "from", "at", "in", "on", "by", "about", "of",
        "into", "over", "under", "after", "before", "during", "until", "through",
        "between", "around", "without", "than", "or",
    ]

    static func continues(_ phrase: String, after typed: String) -> Bool {
        guard let last = typed.last, ".?".contains(last) else { return false }
        let first = phrase.prefix { $0.isLetter || $0 == "'" }
        guard !first.isEmpty else { return false }
        let word = first.lowercased()
        if phrase.first?.isLowercase == true { return !freshStarts.contains(word) }
        return last == "?" && questionContinuers.contains(word)
    }

    static func openSentence(in text: String) -> String {
        text.split(omittingEmptySubsequences: false, whereSeparator: { ".?!\n".contains($0) }).last.map(String.init) ?? ""
    }

    static func carrying(_ phrase: String, sentence: String) -> String {
        let first = phrase.prefix { !".?!".contains($0) }
        return asks(Token.split(sentence + " " + first).map(\.key)) ? asking(phrase) : phrase
    }

    static func asking(_ phrase: String) -> String {
        let end = phrase.indices.first { ".?!".contains(phrase[$0]) && (phrase.index(after: $0) == phrase.endIndex || phrase[phrase.index(after: $0)].isWhitespace) }
        guard let end, phrase[end] == "." else { return phrase }
        return phrase.replacingCharacters(in: end...end, with: "?")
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
        "under", "during", "until", "through", "between", "around", "without",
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
        var glued = true
        while index < tokens.count {
            let token = tokens[index]
            let article = index > 0 && ["a", "the", "another", "one"].contains(tokens[index - 1].key)
            if token.key == "new", !article, index + 1 < tokens.count, ["line", "paragraph"].contains(tokens[index + 1].key) {
                text = text.trimmingCharacters(in: .whitespaces)
                if tokens[index + 1].key == "line", text.hasSuffix(",") { text.removeLast() }
                if tokens[index + 1].key == "line", endsListLine(text) { text.removeLast() }
                text = closingBullet(text)
                text += tokens[index + 1].key == "line" ? "\n" : "\n\n"
                index += 2
                if index < tokens.count, tokens[index].key == "bullet" {
                    text += "- "
                    index += 1
                    if index < tokens.count, tokens[index].key == "point" { index += 1 }
                }
                capitalize = true
                glued = true
                continue
            }
            let word = capitalize ? token.lead + token.word.prefix(1).uppercased() + token.word.dropFirst() + token.tail : token.text
            text += (glued ? "" : " ") + word
            capitalize = false
            glued = false
            index += 1
        }
        return closingBullet(text)
    }

    static func endsListLine(_ text: String) -> Bool {
        guard text.hasSuffix("."), let start = text.lastIndex(of: "\n") else { return false }
        return text[start...].split(separator: " ").count <= 3
    }

    static func bulleted(_ phrase: String) -> String {
        var words = phrase.split(separator: " ")[...]
        guard words.count > 1, words.first?.lowercased().trimmingCharacters(in: .punctuationCharacters) == "bullet" else { return phrase }
        words = words.dropFirst()
        if words.count > 1, words.first?.lowercased().trimmingCharacters(in: .punctuationCharacters) == "point" { words = words.dropFirst() }
        let rest = words.joined(separator: " ")
        return closingBullet("- " + rest.prefix(1).uppercased() + rest.dropFirst())
    }

    private static func closingBullet(_ text: String) -> String {
        let line = text.split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
        return line.hasPrefix("- ") && text.hasSuffix(".") ? String(text.dropLast()) : text
    }

    private static let newClause: Set<String> = ["there's", "it's", "that's", "i'm", "i'll", "we're", "we'll", "you're", "they're", "he's", "she's", "there"]
    private static let keepsComma: Set<String> = ["said", "says", "asked", "well", "yeah", "yes", "okay", "ok", "hi", "hey", "oh", "no"]
    private static let fillers: Set<String> = ["um", "umm", "uh", "uhh", "uhhh", "uhm", "ah", "ahm", "eh", "ehm", "erm", "er", "hmm", "hm", "mm", "mmm"]

    private static func removeFillers(_ tokens: [Token]) -> [Token] {
        var kept: [Token] = []
        var capitalizeNext = false
        for (index, token) in tokens.enumerated() {
            let opensSentence = kept.last.map(\.endsSentence) ?? true
            guard fillers.contains(token.key) || token.key == "hum" && token.tail == "," && opensSentence else {
                var token = token
                if capitalizeNext { token.word = token.word.prefix(1).uppercased() + token.word.dropFirst() }
                capitalizeNext = false
                kept.append(token)
                continue
            }
            let startsSentence = kept.last.map(\.endsSentence) ?? true
            if startsSentence { capitalizeNext = true }
            let next = tokens.dropFirst(index + 1).first { !fillers.contains($0.key) }
            if [",", ""].contains(token.tail), let last = kept.indices.last, !keepsComma.contains(kept[last].key) {
                let sentenceStart = kept.lastIndex(where: \.endsSentence).map { $0 + 1 } ?? 0
                let sentence = last + 1 - sentenceStart
                let commaPair = kept[last].tail == "," && token.tail == ","
                let barePause = kept[last].tail.isEmpty && token.tail.isEmpty && !subordinators.contains(kept[sentenceStart].key)
                if (commaPair || barePause), sentence >= 3, let next, newClause.contains(next.key) {
                    kept[last].tail = "."
                    capitalizeNext = true
                } else if kept[last].tail == "," {
                    kept[last].tail = ""
                }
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
            let commaRepeat = tokens[index].tail == "," && !repeatable.contains(tokens[index].key)
            let pastPerfect = tokens[index].key == "had" && index > 0 && tokens[index - 1].key.hasSuffix("'d")
            if end - index >= 3 || end - index == 2 && ((doubled.contains(tokens[index].key) || pastPerfect) && tokens[index].tail.isEmpty || commaRepeat) {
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

    private static let doubled: Set<String> = [
        "i", "the", "a", "an", "to", "we", "you", "it", "my", "and", "in", "on", "for", "of", "i'll", "i'm", "i've", "i'd", "we're", "we'll",
        "it's", "he", "she", "they", "what", "so", "but", "get", "is", "was", "can", "with", "at", "this", "your", "our", "say",
    ]
    private static let repeatable: Set<String> = ["very", "really", "so", "much", "many", "no", "yes", "yeah", "okay", "please", "go", "far", "more", "again", "over", "wait", "now", "hello", "hi", "hey", "ha", "bye", "come", "faster", "slowly", "never", "always"]
    private static let openers: Set<String> = ["ya", "hi", "hey", "hello", "yeah", "yes", "yep", "yup", "nope", "okay", "ok", "alright", "sure", "oh", "no"]
    private static let greetings: Set<String> = ["hi", "hey", "hello"]
    private static let clauseStarts: Set<String> = [
        "can", "could", "would", "will", "are", "is", "do", "did", "how", "what", "where", "when", "why", "please", "just", "let's",
        "i", "i'm", "i'll", "i've", "i'd", "we", "we're", "we'll", "you", "you're", "it's", "that's", "thanks", "thank",
    ]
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
            if key == "wait", sentenceStart, tokens[index].tail.isEmpty, index + 1 < tokens.count, askers.union(whWords).contains(tokens[index + 1].key) {
                tokens[index].tail = ","
            }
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
            if looksLikeName, !nextInterjects, greetings.contains(key), next.tail.isEmpty, index + 2 < tokens.count, clauseStarts.contains(tokens[index + 2].key) {
                tokens[index + 1].tail = ","
            }
            if key == "no", ["worries", "problem"].contains(next.key), next.tail.isEmpty, index + 2 < tokens.count, clauseStarts.contains(tokens[index + 2].key) {
                tokens[index + 1].tail = ","
            }
            if phrases.contains(next.key) || looksLikeName && !nextInterjects || key == "no" { continue }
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

    static func isMonth(_ word: String) -> Bool { months.contains(word) && word != "may" }

    static func isQuantity(_ word: String) -> Bool {
        isCardinal(word) || word.first?.isNumber == true || word.hasPrefix("$")
    }

    private static let measures: Set<String> = [
        "kilometers", "kilometer", "km", "miles", "mile", "meters", "meter", "centimeters", "centimeter", "millimeters", "inches", "inch",
        "feet", "foot", "pounds", "pound", "lb", "lbs", "kilograms", "kilos", "kg", "grams", "ounces", "oz", "degrees", "degree",
        "gigabytes", "megabytes", "terabytes", "gb", "mb", "tb", "liters", "cups", "teaspoons", "tablespoons", "x",
    ]
    private static let labels: Set<String> = ["extension", "ext", "apartment", "apt", "suite", "unit", "room", "version", "page", "chapter", "gate", "platform", "step", "level", "season", "episode"]
    private static let months: Set<String> = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]

    static func rewrite(_ tokens: [Token]) -> [Token] {
        let tokens = joinMeridiem(expandRepeats(splitHyphens(tokens)))
        var out: [Token] = []
        var index = 0
        while index < tokens.count {
            if let (token, used) = phoneNumber(tokens, from: index, after: out.last) ?? number(tokens, from: index, after: out.last) ?? clockNumeral(tokens, from: index, after: out.last) ?? numeral(tokens, from: index) {
                var token = token
                let digits = token.word.filter(\.isNumber)
                if out.last?.key == "plus", token.word.allSatisfy({ $0.isNumber || $0 == "-" }), digits.count == 11, digits.hasPrefix("1") {
                    token.word = "+1 " + grouped(String(digits.dropFirst()))
                }
                if token.word.hasPrefix("+"), out.last?.key == "plus" {
                    out.removeLast()
                }
                if let month = out.indices.last, months.contains(out[month].key), token.word.first?.isNumber == true {
                    out[month].word = out[month].word.prefix(1).uppercased() + out[month].word.dropFirst()
                }
                out.append(token)
                index += used
            } else {
                out.append(tokens[index])
                index += 1
            }
        }
        for index in out.indices.dropFirst() where out[index].key == "extension" && out[index - 1].tail.isEmpty && out[index - 1].word.contains("-") && out[index - 1].word.last?.isNumber == true {
            out[index - 1].tail = ","
        }
        return joinRanges(joinCents(out))
    }

    private static func expandRepeats(_ tokens: [Token]) -> [Token] {
        var out: [Token] = []
        var index = 0
        while index < tokens.count {
            let count = ["double": 2, "triple": 3][tokens[index].key]
            if let count, tokens[index].tail.isEmpty, index + 1 < tokens.count, units[tokens[index + 1].key] != nil || tokens[index + 1].key == "oh" {
                let digit = tokens[index + 1]
                out += (0..<count).map { copy in Token(lead: copy == 0 ? tokens[index].lead : "", word: digit.word.lowercased(), tail: copy == count - 1 ? digit.tail : "") }
                index += 2
                continue
            }
            out.append(tokens[index])
            index += 1
        }
        return out
    }

    private static func smallValue(_ token: Token) -> Int? {
        Int(token.word) ?? units[token.key] ?? teens[token.key] ?? tens[token.key]
    }

    private static func joinCents(_ tokens: [Token]) -> [Token] {
        var tokens = tokens
        var index = 0
        while index + 3 < tokens.count {
            let dollars = tokens[index]
            if dollars.word.hasPrefix("$"), Int(dollars.word.dropFirst().replacingOccurrences(of: ",", with: "")) != nil, [",", ""].contains(dollars.tail),
               tokens[index + 1].key == "and", let cents = smallValue(tokens[index + 2]), cents < 100, tokens[index + 2].tail.isEmpty,
               ["cents", "cent"].contains(tokens[index + 3].key) {
                tokens[index].word += String(format: ".%02d", cents)
                tokens[index].tail = tokens[index + 3].tail
                tokens.removeSubrange((index + 1)...(index + 3))
            }
            index += 1
        }
        return tokens
    }

    private static func joinRanges(_ tokens: [Token]) -> [Token] {
        var tokens = tokens
        for index in tokens.indices.dropFirst().dropLast() where tokens[index].key == "to" && tokens[index - 1].tail.isEmpty && tokens[index].tail.isEmpty {
            guard let low = smallValue(tokens[index - 1]), let high = smallValue(tokens[index + 1]), low != high else { continue }
            let after = index + 2 < tokens.count ? tokens[index + 2].key : ""
            let closes = !tokens[index + 1].tail.isEmpty || index + 2 == tokens.count
            guard closes || measures.contains(after) || timeUnits.contains(after) else { continue }
            tokens[index - 1].word = "\(low)"
            tokens[index + 1].word = "\(high)"
        }
        return tokens
    }

    private static let timeUnits: Set<String> = ["seconds", "minutes", "hours", "days", "weeks", "months", "years", "people", "times", "pm", "am"]

    private static func joinMeridiem(_ tokens: [Token]) -> [Token] {
        var out: [Token] = []
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            let afterNumber = out.last.map { isCardinal($0.key) || $0.key.allSatisfy(\.isNumber) && !$0.key.isEmpty } == true
            let next = index + 1 < tokens.count ? tokens[index + 1] : nil
            if afterNumber, ["a", "p"].contains(token.key), ["m", "n"].contains(next?.key) {
                out.append(Token(lead: token.lead, word: token.key + "m", tail: next!.tail.isEmpty ? token.tail.trimmingCharacters(in: CharacterSet(charactersIn: ",")) : next!.tail))
                index += 2
                continue
            }
            if afterNumber, token.word == "P", token.endsSentence {
                out.append(Token(lead: token.lead, word: "pm", tail: token.tail))
                index += 1
                continue
            }
            if token.key == "p", out.count >= 2,
               let hour = smallValue(out[out.count - 2]), (1...12).contains(hour), out[out.count - 2].tail.isEmpty,
               let minute = smallValue(out[out.count - 1]), (10...59).contains(minute), out[out.count - 1].tail.isEmpty {
                out.append(Token(lead: token.lead, word: "pm", tail: token.tail))
                index += 1
                continue
            }
            out.append(token)
            index += 1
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

    private static func phoneNumber(_ tokens: [Token], from start: Int, after previous: Token?) -> (Token, Int)? {
        var end = start
        while end < tokens.count, isDigit(tokens[end].key), end == start || ["", ","].contains(tokens[end - 1].tail) { end += 1 }
        let run = tokens[start..<end]
        guard run.count >= 7, run.dropLast().contains(where: { $0.tail == "," }), tokens[start].key != "oh" else { return nil }
        let digits = run.map { String(units[$0.key] ?? 0) }.joined()
        let tail = tokens[end - 1].tail
        let international = previous?.key == "plus" && digits.count == 11 && digits.hasPrefix("1")
        return (Token(lead: tokens[start].lead, word: international ? "+1 " + grouped(String(digits.dropFirst())) : grouped(digits), tail: tail), run.count)
    }

    private static func number(_ tokens: [Token], from start: Int, after previous: Token?) -> (Token, Int)? {
        var words: [String] = []
        var end = start
        let dated = previous.map { months.contains($0.key) && ($0.key != "may" || $0.word == "May") } == true
        while end < tokens.count {
            let word = spelled(tokens[end].key)
            let next = end + 1 < tokens.count ? spelled(tokens[end + 1].key) : ""
            let joins: Bool
            if words.isEmpty {
                joins = isCardinal(word) && scales[word] == nil || ["a", "an"].contains(word) && ["hundred", "thousand"].contains(next) || (ordinals[word] ?? 0) >= 10 || dated && ordinals[word] != nil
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
        guard !words.isEmpty, let reading = read(words, clock: clock, dated: dated) else { return nil }
        var text: String
        var consumesUnit = true
        switch reading {
        case .small(let value):
            if clock, (1...12).contains(value) {
                text = "\(value) \(unit.uppercased())"
            } else if let decorated = decorate("\(value)", unit) {
                text = decorated
            } else if halved(tokens, at: end) {
                text = "\(value).5"
                consumesUnit = false
                end += 3
            } else if measures.contains(unit) || previous.map({ labels.contains($0.key) }) == true || dated {
                text = "\(value)"
                consumesUnit = false
                if previous.map({ labels.contains($0.key) }) == true, tokens[end - 1].tail.isEmpty, end < tokens.count, tokens[end].word.count == 1, tokens[end].word.first?.isUppercase == true {
                    text += tokens[end].word
                    consumesUnit = true
                }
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
            if clock, let number = Int(value), (1...12).contains(number) {
                text = "\(number) " + unit.uppercased()
            } else if clock, let number = Int(value), (1...12).contains(number / 100), number % 100 < 60 {
                text = String(format: "%d:%02d ", number / 100, number % 100) + unit.uppercased()
            } else {
                text = decorate(value, unit) ?? value
                consumesUnit = text != value
            }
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
        case "dollars", "dollar", "bucks": "$" + (Int(text).map { written($0, words: ["thousand"]) } ?? text)
        default: nil
        }
    }


    private enum Reading {
        case small(Int)
        case pair(Int, Int, spokenZero: Bool)
        case value(String)
    }

    private static func halved(_ tokens: [Token], at end: Int) -> Bool {
        end + 3 < tokens.count && tokens[end - 1].tail.isEmpty && tokens[end..<(end + 3)].map(\.key) == ["and", "a", "half"]
            && tokens[end + 1].tail.isEmpty && tokens[end].tail.isEmpty && tokens[end + 2].tail.isEmpty && measures.contains(tokens[end + 3].key)
    }

    private static func read(_ words: [String], clock: Bool, dated: Bool) -> Reading? {
        if let point = words.firstIndex(of: "point") {
            var fraction = Array(words[(point + 1)...])
            let scale = ["million", "billion"].contains(fraction.last ?? "") ? " " + fraction.removeLast() : ""
            let whole = point == 0 ? 0 : cardinal(Array(words[..<point]))
            guard let whole, !fraction.isEmpty, fraction.allSatisfy(isDigit) else { return nil }
            return .value("\(whole)." + fraction.map { String(units[$0] ?? 0) }.joined() + scale)
        }
        if let last = words.last, let ordinal = ordinals[last] {
            let rest = Array(words.dropLast())
            if rest.isEmpty { return ordinal >= 10 || dated ? .value("\(ordinal)" + suffix(ordinal)) : nil }
            guard ordinal < 100, let base = cardinal(rest), base % 10 == 0 else { return nil }
            return .value("\(base + ordinal)" + suffix(base + ordinal))
        }
        if words.count >= 3, words.allSatisfy(isDigit), words[0] != "oh", !(clock && words.count == 3 && words[1] == "oh") {
            return .value(grouped(words.map { String(units[$0] ?? 0) }.joined()))
        }
        if let dialed = dialed(words) { return .value(dialed) }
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

    private static func dialed(_ words: [String]) -> String? {
        guard words.allSatisfy({ isDigit($0) || tens[$0] != nil }), words.count(where: isDigit) >= 3 else { return nil }
        var digits = ""
        var index = 0
        while index < words.count {
            if let ten = tens[words[index]] {
                let unit = index + 1 < words.count ? units[words[index + 1]] : nil
                digits += String(ten + (unit ?? 0))
                index += unit == nil ? 1 : 2
            } else {
                digits += String(units[words[index]] ?? 0)
                index += 1
            }
        }
        return [7, 10, 11].contains(digits.count) ? grouped(digits) : nil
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
        case 11 where characters[0] == "1": return "1-" + grouped(String(characters[1...]))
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

enum WebAddress {
    private static let endings: Set<String> = ["com", "org", "net", "io", "dev", "app", "co", "edu", "gov", "ai", "me", "us", "uk", "ca", "tv", "xyz"]
    private static let files: [String: String] = ["json": "json", "jason": "json", "js": "js", "ts": "ts", "md": "md", "txt": "txt", "swift": "swift", "py": "py", "yaml": "yaml", "yml": "yml", "html": "html", "css": "css", "env": "env", "plist": "plist"]
    private static let notNames: Set<String> = ["you", "me", "him", "her", "us", "them", "it", "look", "is", "are", "was", "be", "on", "up", "out", "me", "go", "site", "page", "website"]

    static func join(_ tokens: [Token]) -> [Token] {
        var out: [Token] = []
        var index = 0
        while index < tokens.count {
            guard let (host, used) = host(tokens, from: index) else {
                out.append(tokens[index])
                index += 1
                continue
            }
            var address = host
            var end = index + used
            while end + 1 < tokens.count, tokens[end - 1].tail.isEmpty, tokens[end].key == "slash", tokens[end].tail.isEmpty, isPart(tokens[end + 1]) {
                address.word += "/" + tokens[end + 1].key
                address.tail = tokens[end + 1].tail
                end += 2
            }
            if out.count >= 2, out[out.count - 1].key == "at", out[out.count - 1].tail.isEmpty, out[out.count - 1].lead.isEmpty, let local = localPart(out.dropLast()) {
                out.removeLast(local.used + 1)
                address = Token(lead: local.token.lead, word: local.token.word + "@" + address.word, tail: address.tail)
            }
            out.append(address)
            index = end
        }
        return out
    }

    static func www(_ tokens: [Token]) -> [Token] {
        var tokens = tokens
        for index in tokens.indices.reversed() where index + 2 < tokens.count {
            let run = tokens[index...(index + 2)]
            guard run.allSatisfy({ ["dub", "w"].contains($0.key) }), run.dropLast().allSatisfy({ $0.tail.isEmpty }) else { continue }
            tokens.replaceSubrange(index...(index + 2), with: [Token(lead: tokens[index].lead, word: "www", tail: tokens[index + 2].tail)])
        }
        return tokens
    }

    private static func isPart(_ token: Token) -> Bool {
        !token.key.isEmpty && token.key.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
    }

    private static func host(_ tokens: [Token], from start: Int) -> (Token, Int)? {
        var parts: [String] = []
        var end = start
        while end < tokens.count, isPart(tokens[end]) {
            parts.append(tokens[end].key)
            if tokens[end].tail.isEmpty, end + 2 < tokens.count, tokens[end + 1].key == "dot", tokens[end + 1].tail.isEmpty, isPart(tokens[end + 2]) {
                end += 2
            } else if tokens[end].tail == ".", end + 1 < tokens.count, tokens[end + 1].lead.isEmpty, tokens[end + 1].word.dropFirst().allSatisfy({ $0.isUppercase == tokens[end + 1].word.first!.isUppercase }), endings.contains(tokens[end + 1].key) || files[tokens[end + 1].key] != nil || tokens[end].key == "www" && isPart(tokens[end + 1]) {
                end += 1
            } else {
                break
            }
        }
        guard parts.count >= 2, let last = parts.last, endings.contains(last) || files[last] != nil else { return nil }
        if parts.count >= 3, parts[0] == "w", endings.contains(last) { parts[0] = "www" }
        if let file = files[last] { parts[parts.count - 1] = file }
        return (Token(lead: tokens[start].lead, word: parts.joined(separator: "."), tail: tokens[end].tail), end + 1 - start)
    }

    private static let emailLeads: Set<String> = ["is", "to", "from", "at", "email", "address", "reach", "contact"]

    private static func localPart(_ tokens: ArraySlice<Token>) -> (token: Token, used: Int)? {
        guard let last = tokens.last, isPart(last), last.tail.isEmpty, !notNames.contains(last.key) else { return nil }
        var word = last.key
        var used = 1
        var index = tokens.endIndex - 1
        while true {
            if index - 2 >= tokens.startIndex, ["dot", "plus", "underscore"].contains(tokens[index - 1].key), tokens[index - 1].tail.isEmpty, isPart(tokens[index - 2]), tokens[index - 2].tail.isEmpty {
                word = tokens[index - 2].key + ["dot": ".", "plus": "+", "underscore": "_"][tokens[index - 1].key]! + word
                used += 2
                index -= 2
            } else if index - 1 >= tokens.startIndex, tokens[index - 1].tail == ".", isPart(tokens[index - 1]), !notNames.contains(tokens[index - 1].key),
                      index - 2 < tokens.startIndex || emailLeads.contains(tokens[index - 2].key) {
                word = tokens[index - 1].key + "." + word
                used += 1
                index -= 1
            } else {
                break
            }
        }
        return (Token(lead: tokens[index].lead, word: word, tail: ""), used)
    }
}
