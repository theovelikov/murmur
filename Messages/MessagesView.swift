import SwiftUI

struct MessagesView: View {
    let dictation: LiveDictation

    var body: some View {
        VStack(spacing: 8) {
            notice
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.8))
                .frame(maxWidth: .infinity, alignment: .leading)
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
            Text(hint)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white.opacity(0.45))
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

    private var hint: String {
        switch dictation.phase {
        case .idle: "Tap to talk"
        case .listening: "Tap to finish"
        case .finishing: ""
        }
    }

    @ViewBuilder
    private var notice: some View {
        if let error = dictation.errorMessage {
            Text(error)
        } else {
            modelNotice
        }
    }

    @ViewBuilder
    private var modelNotice: some View {
        switch dictation.modelState {
        case .downloading(let fraction):
            ProgressView(value: fraction) { Text("Downloading the speech model, one time only") }
                .tint(.white)
        case .failed:
            Text("The speech model couldn't download. Check your connection, then close and reopen Murmur here.")
        case .loading:
            Text("Loading the speech model. Keep talking, your words will catch up.")
        case .idle, .ready:
            EmptyView()
        }
    }
}
