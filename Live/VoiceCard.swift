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
            VoiceWave(dictation: dictation, palette: palette)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 20)
            captionView
                .frame(height: 30)
        }
        .background(palette.surface, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(palette.border, lineWidth: 1))
        .contentShape(.rect(cornerRadius: 16))
        .onTapGesture(perform: toggle)
        .sensoryFeedback(.impact(weight: .light), trigger: dictation.phase == .listening) { _, listening in listening }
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

    @ViewBuilder private var captionView: some View {
        if dictation.phase == .idle, dictation.isPolishing {
            Label("Polishing…", systemImage: "sparkles")
                .font(.footnote.weight(.medium))
                .foregroundStyle(palette.accentInk)
        } else if dictation.phase == .idle, canListen {
            Label(caption, systemImage: "mic.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(palette.accentInk)
        } else {
            Text(caption)
                .font(.footnote)
                .foregroundStyle(palette.muted)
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
                if dictation.phase == .finishing || (dictation.phase == .idle && dictation.isPolishing) {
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
    let accentInk: Color
    let accentSoft: Color
    let surface: Color
    let border: Color
    let muted: Color

    init(_ scheme: ColorScheme) {
        let dark = scheme == .dark
        accent = dark ? Color(red: 0.949, green: 0.549, blue: 0.733) : Color(red: 0.855, green: 0.345, blue: 0.576)
        accentInk = dark ? accent : Color(red: 0.69, green: 0.2, blue: 0.42)
        accentSoft = accent.opacity(0.2)
        surface = dark ? Color(red: 0.17, green: 0.163, blue: 0.167) : .white
        border = Color(white: 0.5).opacity(0.2)
        muted = (dark ? Color(white: 0.96) : Color(white: 0.1)).opacity(0.6)
    }
}

private struct VoiceWave: View {
    let dictation: LiveDictation
    let palette: VoicePalette
    @State private var motion = WaveMotion()

    private static let half = 15
    private static let rest: CGFloat = 6
    private static let ripple = 0.035

    var body: some View {
        let phase = dictation.phase
        GeometryReader { geometry in
            TimelineView(.animation(paused: phase == .idle)) { context in
                bars(in: geometry.size, phase: phase, at: context.date.timeIntervalSinceReferenceDate)
            }
        }
        .onChange(of: phase) { _, phase in
            motion.reset()
            if phase == .listening {
                let level = dictation.level
                motion.target = level.isFinite ? Double(level) : 0
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func bars(in size: CGSize, phase: LiveDictation.Phase, at time: Double) -> some View {
        let count = Self.half * 2 + 1
        let slot = size.width > 0 ? size.width / CGFloat(count) : 8
        let barWidth = max(2, min(6, slot * 0.6))
        let spacing = max(0, slot - barWidth)
        let tallest = max(Self.rest, size.height - 12)
        let _ = {
            if phase == .listening {
                let level = dictation.level
                motion.target = level.isFinite ? Double(level) : 0
            }
        }()
        let levels = phase == .listening ? motion.levels(at: time, bars: Self.half + 1, spacing: Self.ripple) : []
        HStack(spacing: spacing) {
            ForEach(0..<count, id: \.self) { index in
                let distance = abs(index - Self.half)
                let height = barHeight(distance: distance, phase: phase, levels: levels, tallest: tallest, at: time)
                let color = barColor(distance: distance, phase: phase, at: time)
                Capsule()
                    .fill(color)
                    .frame(width: barWidth, height: height)
            }
        }
        .frame(width: max(0, size.width), height: max(0, size.height), alignment: .center)
    }

    private func barHeight(distance: Int, phase: LiveDictation.Phase, levels: [Double], tallest: CGFloat, at time: Double) -> CGFloat {
        switch phase {
        case .listening:
            let sample = distance < levels.count && levels[distance].isFinite ? levels[distance] : 0
            return Self.rest + pow(min(1, max(0, sample * envelope(distance))), 1.2) * (tallest - Self.rest)
        case .idle:
            return Self.rest
        case .starting, .finishing:
            return Self.rest + 14 * pulse(time: time, distance: distance)
        }
    }

    private func barColor(distance: Int, phase: LiveDictation.Phase, at time: Double) -> Color {
        switch phase {
        case .listening:
            return palette.accent
        case .idle:
            return palette.muted.opacity(0.3)
        case .starting, .finishing:
            return palette.accent.opacity(0.3 + 0.4 * pulse(time: time, distance: distance))
        }
    }

    private func envelope(_ distance: Int) -> Double {
        1 - 0.55 * pow(Double(distance) / Double(Self.half), 2)
    }

    private func pulse(time: Double, distance: Int) -> Double {
        (1 - cos((time - Double(distance) * 0.06) / 0.9 * 2 * .pi)) / 2
    }
}

@MainActor
final class WaveMotion {
    var target = 0.0
    private var current = 0.0
    private var samples: [(time: Double, value: Double)] = []

    func levels(at now: Double, bars: Int, spacing: Double) -> [Double] {
        let elapsed = min(0.1, max(0, now - (samples.last?.time ?? now)))
        let settle = target > current ? 0.05 : 0.14
        current += (target - current) * (1 - exp(-elapsed / settle))
        samples.append((now, current))
        let oldest = now - Double(bars) * spacing - 0.1
        if let keep = samples.firstIndex(where: { $0.time >= oldest }), keep > 0 {
            samples.removeFirst(keep)
        }
        return (0..<bars).map { value(at: now - Double($0) * spacing) }
    }

    func reset() {
        target = 0
        current = 0
        samples = []
    }

    private func value(at time: Double) -> Double {
        guard let after = samples.firstIndex(where: { $0.time >= time }) else { return current }
        guard after > 0 else { return samples[after].value }
        let before = samples[after - 1]
        let next = samples[after]
        let progress = (time - before.time) / max(next.time - before.time, 1e-6)
        return before.value + (next.value - before.value) * progress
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
