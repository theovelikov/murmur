import SwiftUI
import UIKit

struct KeyboardControls {
    let globe: ((UIButton) -> Void)?
    let delete: () -> Void
    let space: () -> Void
    let newline: () -> Void
}

struct KeyboardView: View {
    let dictation: LiveDictation
    let hasFullAccess: Bool
    let controls: KeyboardControls

    var body: some View {
        VStack(spacing: 0) {
            notice
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.8))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 12)
            VoiceStrands(phase: dictation.phase, level: dictation.level)
                .frame(maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    Text(hint)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.45))
                        .padding(.bottom, 6)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    guard hasFullAccess else { return }
                    Task { await dictation.toggle() }
                }
                .accessibilityElement()
                .accessibilityLabel(dictation.phase == .listening ? "Finish dictation" : "Start dictation")
                .accessibilityAddTraits(.isButton)
            HStack(spacing: 8) {
                if let globe = controls.globe {
                    GlobeKey(wire: globe)
                        .frame(width: 48, height: 44)
                }
                Key(label: "space", action: controls.space)
                Key(systemImage: "delete.left", label: "Delete", action: controls.delete)
                    .frame(width: 56)
                Key(systemImage: "return", label: "Return", action: controls.newline)
                    .frame(width: 56)
            }
            .frame(height: 44)
            .padding(.horizontal, 8)
            .padding(.bottom, 6)
        }
        .background(Color.black)
        .environment(\.colorScheme, .dark)
    }

    private var hint: String {
        guard hasFullAccess else { return "" }
        switch dictation.phase {
        case .idle: return "Tap to talk"
        case .listening: return "Tap to finish"
        case .finishing: return ""
        }
    }

    @ViewBuilder
    private var notice: some View {
        if !hasFullAccess {
            Text("Turn on Allow Full Access to dictate: Settings › Apps › Murmur › Keyboards.")
        } else if let error = dictation.errorMessage {
            Text(error)
        } else {
            switch dictation.modelState {
            case .downloading(let fraction):
                ProgressView(value: fraction) { Text("Downloading the speech model, one time only") }
                    .tint(.white)
            case .failed:
                Text("The speech model couldn't load. Check your connection, then switch keyboards and back.")
            case .loading:
                Text("Loading the speech model. Keep talking, your words will catch up.")
            case .idle, .ready:
                Text(" ")
            }
        }
    }
}

private struct Key: View {
    var systemImage: String?
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let systemImage {
                    Image(systemName: systemImage)
                } else {
                    Text(label)
                }
            }
            .font(.body)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
        }
        .accessibilityLabel(label)
    }
}

private struct GlobeKey: UIViewRepresentable {
    let wire: (UIButton) -> Void

    func makeUIView(context: Context) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.image = UIImage(systemName: "globe")
        configuration.baseBackgroundColor = UIColor.white.withAlphaComponent(0.14)
        configuration.baseForegroundColor = .white
        configuration.cornerStyle = .medium
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = "Next keyboard"
        wire(button)
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {}
}
