import SwiftUI

struct MessagesView: View {
    let dictation: LiveDictation

    var body: some View {
        VStack(spacing: 10) {
            Text(dictation.errorMessage ?? dictation.transcript)
                .font(.body)
                .foregroundStyle(dictation.errorMessage == nil ? .primary : .secondary)
                .lineLimit(2, reservesSpace: true)
                .truncationMode(.head)
                .frame(maxWidth: .infinity, alignment: .leading)
            VoiceCard(dictation: dictation, listeningHint: "Tap to add to your message", finishingHint: "Adding…")
        }
        .padding(12)
    }
}
