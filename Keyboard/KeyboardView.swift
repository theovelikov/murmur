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
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
            }
            VoiceCard(dictation: dictation, canListen: hasFullAccess)
                .padding(.horizontal, 8)
                .padding(.top, 8)
                .padding(.bottom, 8)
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
            .foregroundStyle(Color.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(KeyStyle())
        .accessibilityLabel(label)
    }
}

private struct KeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(KeyShape(pressed: configuration.isPressed))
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
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(KeyShape(pressed: repeating != nil))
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
        configuration.baseBackgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.3) : .white }
        configuration.baseForegroundColor = .label
        configuration.cornerStyle = .medium
        let button = UIButton(configuration: configuration)
        button.accessibilityLabel = "Next keyboard"
        wire(button)
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {}
}

private struct KeyShape: View {
    let pressed: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(colorScheme == .dark ? Color.white.opacity(pressed ? 0.45 : 0.3) : Color.white.opacity(pressed ? 0.6 : 1))
            .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.3), radius: 0, y: 1)
    }
}
