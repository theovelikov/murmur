import SwiftUI

struct MessagesView: View {
    let dictation: LiveDictation

    var body: some View {
        VStack(spacing: 8) {
            if let error = dictation.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text(dictation.transcript)
                .font(.title3)
                .foregroundStyle(.white)
                .lineLimit(3)
                .truncationMode(.head)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
            VoiceStrands(phase: dictation.phase, level: dictation.level)
                .frame(height: 110)
                .padding(.horizontal, -16)
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(Color.black.ignoresSafeArea())
        .contentShape(Rectangle())
        .onTapGesture {
            Task { await dictation.toggle() }
        }
        .accessibilityElement()
        .accessibilityLabel(dictation.phase == .listening ? "Finish dictation" : "Start dictation")
        .accessibilityAddTraits(.isButton)
        .environment(\.colorScheme, .dark)
    }
}
