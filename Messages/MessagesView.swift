import SwiftUI

struct MessagesView: View {
    let dictation: LiveDictation

    var body: some View {
        VStack(spacing: 10) {
            if let error = dictation.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !dictation.transcript.isEmpty {
                Text(dictation.transcript)
                    .font(.body)
                    .lineLimit(2)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            VoiceCard(dictation: dictation, listeningHint: "Tap to add to your message", finishingHint: "Adding…")
        }
        .padding(12)
    }
}
