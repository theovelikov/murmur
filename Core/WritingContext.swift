import UIKit

enum WritingContext: Equatable, Sendable {
    case general
    case message(people: [String])
    case search
    case code
    case address

    struct Field {
        var keyboardType: UIKeyboardType = .default
        var returnKeyType: UIReturnKeyType = .default
        var autocorrection: UITextAutocorrectionType = .default
        var spellChecking: UITextSpellCheckingType = .default
        var contentType: UITextContentType?
        var people: [String]?
    }

    private static let addressContentTypes: Set<UITextContentType> = [
        .URL, .emailAddress, .username, .password, .newPassword, .oneTimeCode,
    ]

    init(_ field: Field) {
        if [.URL, .emailAddress].contains(field.keyboardType) || field.contentType.map(Self.addressContentTypes.contains) == true {
            self = .address
        } else if field.keyboardType == .webSearch || [.search, .google, .yahoo].contains(field.returnKeyType) {
            self = .search
        } else if let people = field.people {
            self = .message(people: people)
        } else if field.returnKeyType == .send {
            self = .message(people: [])
        } else if field.autocorrection == .no, field.spellChecking == .no {
            self = .code
        } else {
            self = .general
        }
    }

    var polishes: Bool { self != .address }

    var people: [String] {
        if case .message(let people) = self { return people }
        return []
    }

    var instructions: String {
        switch self {
        case .general, .address:
            ""
        case .message:
            """
            This is a chat message. Keep the speaker's casual tone and wording; do not make it formal, and do \
            not add greetings or sign-offs. If the message is a single short sentence, leave off the final period.
            """
        case .search:
            "This is a search query. Keep it as spoken, without a final period."
        case .code:
            """
            The speaker is dictating to a coding tool. Speech recognition often mangles technical terms; when a \
            word sounds like a programming term that fits the context, write the term.
            """
        }
    }
}

extension UITextDocumentProxy {
    var writingContext: WritingContext {
        let names = (conversationContext ?? nil).map { context in
            context.participantNameByIdentifier
                .filter { !context.selfIdentifiers.contains($0.key) }
                .compactMap { PersonNameComponentsFormatter.localizedString(from: $0.value, style: .default) }
                .filter { !$0.isEmpty }
                .sorted()
        }
        return WritingContext(.init(
            keyboardType: keyboardType ?? .default,
            returnKeyType: returnKeyType ?? .default,
            autocorrection: autocorrectionType ?? .default,
            spellChecking: spellCheckingType ?? .default,
            contentType: textContentType ?? nil,
            people: names
        ))
    }
}
