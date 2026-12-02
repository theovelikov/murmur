import SwiftUI

struct MessagesView: View {
    let dictation: MessagesDictation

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

private struct VoiceStrands: View {
    let phase: MessagesDictation.Phase
    let level: Float

    @State private var energy: Double = 0

    private static let strands = 9
    private static let gradient = Gradient(colors: [
        Color(red: 0.82, green: 0.8, blue: 1),
        .white,
        Color(red: 0.84, green: 0.93, blue: 1),
        .white,
        Color(red: 0.86, green: 0.82, blue: 1),
    ])

    var body: some View {
        TimelineView(.animation) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                draw(in: &context, size: size, time: time)
            }
        }
        .onChange(of: level) { _, level in
            withAnimation(.easeOut(duration: 0.12)) { energy = min(1, Double(level) * 1.4) }
        }
        .onChange(of: phase) { _, phase in
            if phase != .listening {
                withAnimation(.easeOut(duration: 0.3)) { energy = 0 }
            }
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, time: Double) {
        let mid = size.height / 2
        let speed = phase == .finishing ? 6.0 : phase == .listening ? 2.2 : 0.6
        let rest = phase == .idle ? 0.04 : 0.1
        let amplitude = size.height * 0.45 * (rest + 0.9 * energy)
        let flow = time * speed
        let samples = Int(size.width / 2)
        let shading = GraphicsContext.Shading.linearGradient(Self.gradient, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))

        let paths = (0..<Self.strands).map { strand in
            let spread = Double(strand) / Double(Self.strands - 1) - 0.5
            var path = Path()
            for index in 0...samples {
                let t = Double(index) / Double(samples)
                let envelope = pow(sin(.pi * t), 1.8) * (0.55 + 0.45 * sin(t * 9 + time * 0.9))
                let primary = sin(t * .pi * 7 - flow + spread * 1.4)
                let secondary = sin(t * .pi * 13 + flow * 0.7 - spread * 2.2)
                let y = mid + (primary * 0.75 + secondary * 0.25) * amplitude * envelope * (1 - abs(spread) * 0.5)
                let point = CGPoint(x: t * size.width, y: y)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            return (path, spread)
        }

        var glow = context
        glow.addFilter(.blur(radius: 8))
        glow.opacity = 0.2 + 0.35 * energy
        for (path, _) in paths {
            glow.stroke(path, with: shading, lineWidth: 3)
        }

        for (path, spread) in paths {
            var line = context
            line.opacity = 0.95 - abs(spread) * 1.1
            line.stroke(path, with: shading, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
        }
    }
}
