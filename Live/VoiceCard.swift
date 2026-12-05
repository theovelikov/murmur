import SwiftUI

struct VoiceCard: View {
    let dictation: LiveDictation
    var canListen = true
    var listeningHint = "Tap when you're done"
    var finishingHint = "Finishing…"
    @Environment(\.colorScheme) private var colorScheme

    private var palette: VoicePalette { VoicePalette(colorScheme) }

    var body: some View {
        VStack(spacing: 0) {
            status
                .frame(height: 36)
                .padding(.horizontal, 10)
                .padding(.top, 4)
            VoiceWave(phase: dictation.phase, level: dictation.level, palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 20)
            Text(caption)
                .font(.footnote)
                .foregroundStyle(palette.muted)
                .frame(height: 30)
        }
        .background(palette.surface, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(palette.border, lineWidth: 1))
        .contentShape(.rect(cornerRadius: 16))
        .onTapGesture(perform: toggle)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle() }
    }

    private func toggle() {
        guard canListen, dictation.phase != .finishing else { return }
        Task { await dictation.toggle() }
    }

    private var accessibilityLabel: String {
        if !canListen { return "Dictation needs Full Access" }
        switch dictation.phase {
        case .idle: return "Start dictation"
        case .starting, .listening: return "Finish dictation"
        case .finishing: return "Finishing dictation"
        }
    }

    private var caption: String {
        switch dictation.phase {
        case .idle: canListen ? "Tap to talk" : " "
        case .starting: "Starting mic…"
        case .listening: listeningHint
        case .finishing: finishingHint
        }
    }

    private var status: some View {
        HStack(spacing: 0) {
            Group {
                if dictation.phase == .finishing {
                    Spinner(palette: palette)
                } else if dictation.isActive {
                    RecordingDot(ready: dictation.phase == .listening, palette: palette)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                if dictation.phase == .listening {
                    TimelineView(.periodic(from: dictation.listeningSince, by: 1)) { context in
                        let seconds = max(0, Int(context.date.timeIntervalSince(dictation.listeningSince)))
                        Text(verbatim: String(format: "%d:%02d", seconds / 60, seconds % 60))
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(palette.muted)
                    }
                }
                if dictation.isActive {
                    CancelButton(palette: palette) { dictation.cancel() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

struct VoicePalette {
    let accent: Color
    let accentSoft: Color
    let surface: Color
    let border: Color
    let muted: Color

    init(_ scheme: ColorScheme) {
        let dark = scheme == .dark
        accent = dark ? Color(red: 0.949, green: 0.549, blue: 0.733) : Color(red: 0.855, green: 0.345, blue: 0.576)
        accentSoft = accent.opacity(0.2)
        surface = dark ? Color(red: 0.17, green: 0.163, blue: 0.167) : .white
        border = Color(white: 0.5).opacity(0.2)
        muted = (dark ? Color(white: 0.96) : Color(white: 0.1)).opacity(0.6)
    }
}

private struct VoiceWave: View {
    let phase: LiveDictation.Phase
    let level: Float
    let palette: VoicePalette
    @State private var history = Array(repeating: 0.0, count: Self.half + 1)

    private static let half = 15
    private static let barWidth: CGFloat = 6
    private static let rest: CGFloat = 6

    var body: some View {
        GeometryReader { geometry in
            let tallest = max(Self.rest, geometry.size.height)
            Group {
                if phase == .listening {
                    bars { distance in
                        height(of: history[distance] * envelope(distance), tallest: tallest)
                    } color: { _ in palette.accent }
                    .animation(.linear(duration: 0.08), value: history)
                } else {
                    TimelineView(.animation(paused: phase == .idle)) { context in
                        let time = context.date.timeIntervalSinceReferenceDate
                        bars { distance in
                            phase == .idle ? Self.rest : Self.rest + 14 * pulse(time: time, distance: distance)
                        } color: { distance in
                            phase == .idle ? palette.muted.opacity(0.3) : palette.accent.opacity(0.3 + 0.4 * pulse(time: time, distance: distance))
                        }
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .onChange(of: level) { _, level in
            history = [Double(level)] + history.dropLast()
        }
        .onChange(of: phase) { _, _ in
            history = Array(repeating: 0, count: Self.half + 1)
        }
        .accessibilityHidden(true)
    }

    private func bars(height: @escaping (Int) -> CGFloat, color: @escaping (Int) -> Color) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<(Self.half * 2 + 1), id: \.self) { index in
                let distance = abs(index - Self.half)
                Capsule()
                    .fill(color(distance))
                    .frame(width: Self.barWidth, height: height(distance))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func envelope(_ distance: Int) -> Double {
        1 - 0.55 * pow(Double(distance) / Double(Self.half), 2)
    }

    private func height(of value: Double, tallest: CGFloat) -> CGFloat {
        Self.rest + pow(min(1, max(0, value)), 1.2) * (tallest - Self.rest)
    }

    private func pulse(time: Double, distance: Int) -> Double {
        (1 - cos((time - Double(distance) * 0.06) / 0.9 * 2 * .pi)) / 2
    }
}

private struct RecordingDot: View {
    let ready: Bool
    let palette: VoicePalette

    var body: some View {
        TimelineView(.animation(paused: !ready)) { context in
            let pulse = (context.date.timeIntervalSinceReferenceDate / 1.9).truncatingRemainder(dividingBy: 1)
            let spread = min(1, pulse / 0.7)
            Circle()
                .fill(ready ? palette.accent : palette.muted.opacity(0.45))
                .frame(width: 8, height: 8)
                .background {
                    if ready {
                        Circle()
                            .fill(palette.accentSoft.opacity(1 - spread))
                            .frame(width: 8 + 16 * spread, height: 8 + 16 * spread)
                    }
                }
        }
        .frame(width: 24, height: 24)
        .animation(.easeOut(duration: 0.18), value: ready)
    }
}

private struct Spinner: View {
    let palette: VoicePalette

    var body: some View {
        TimelineView(.animation) { context in
            let turn = (context.date.timeIntervalSinceReferenceDate / 0.7).truncatingRemainder(dividingBy: 1)
            ZStack {
                Circle().stroke(palette.border, lineWidth: 2)
                Circle()
                    .trim(from: 0, to: 0.25)
                    .stroke(palette.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(turn * 360))
            }
            .frame(width: 14, height: 14)
        }
        .frame(width: 24, height: 24)
    }
}

private struct CancelButton: View {
    let palette: VoicePalette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(palette.muted)
                .frame(width: 28, height: 28)
                .background(palette.accentSoft, in: .circle)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Cancel dictation")
    }
}
