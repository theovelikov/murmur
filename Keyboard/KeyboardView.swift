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
            if let notice {
                Text(notice)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
            }
            VoiceStrands(phase: dictation.phase, level: dictation.level)
                .frame(maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    Text(hint)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .contentTransition(.opacity)
                        .animation(.smooth(duration: 0.2), value: hint)
                        .padding(.bottom, 6)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    guard hasFullAccess else { return }
                    Task { await dictation.toggle() }
                }
                .accessibilityElement()
                .accessibilityLabel(dictation.isActive ? "Finish dictation" : "Start dictation")
                .accessibilityAddTraits(.isButton)
            HStack(spacing: 8) {
                if let globe = controls.globe {
                    GlobeKey(wire: globe)
                        .frame(width: 48, height: 44)
                }
                Key(label: "space", action: controls.space)
                RepeatingKey(systemImage: "delete.left", label: "Delete", action: controls.delete)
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
        switch dictation.phase {
        case .idle: hasFullAccess ? "Tap to talk" : ""
        case .starting: "Starting mic…"
        case .listening: "Tap when done"
        case .finishing: "Finishing…"
        }
    }

    private var notice: String? {
        if !hasFullAccess { return "Turn on Allow Full Access for Murmur in Settings › Apps › Murmur › Keyboards." }
        return dictation.errorMessage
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

private struct RepeatingKey: View {
    let systemImage: String
    let label: String
    let action: () -> Void
    @State private var repeating: Task<Void, Never>?

    var body: some View {
        Image(systemName: systemImage)
            .font(.body)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(repeating == nil ? 0.14 : 0.3), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard repeating == nil else { return }
                        action()
                        repeating = Task {
                            try? await Task.sleep(for: .milliseconds(450))
                            while !Task.isCancelled {
                                action()
                                try? await Task.sleep(for: .milliseconds(70))
                            }
                        }
                    }
                    .onEnded { _ in
                        repeating?.cancel()
                        repeating = nil
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { action() }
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
