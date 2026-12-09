import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Preferences.autoStart, store: Preferences.store) private var autoStart = true
    @AppStorage(Preferences.hasCompletedOnboardingKey, store: Preferences.store) private var hasCompletedOnboarding = false
    @State private var sheet: Sheet?
    @State private var copied = false
    @State private var showOriginal = false
    @State private var showingOnboarding = false
    private let controller = DictationController.shared

    private var isAutomatedTest: Bool {
        UserDefaults.standard.string(forKey: "MURMUR_AUDIO_FILE") != nil
            || UserDefaults.standard.string(forKey: "MURMUR_DRAWER_TEST") != nil
    }

    enum Sheet: Identifiable {
        case recents
        case settings

        var id: Self { self }
    }

    var body: some View {
        VStack(spacing: 0) {
            CallHeader(controller: controller, copied: copied)
                .padding(.top, 36)
            Transcript(controller: controller, showOriginal: $showOriginal) { copy($0, original: showOriginal) }
                .padding(.bottom, 20)
            CallControls(controller: controller, copied: copied, sheet: $sheet) {
                if let current = controller.current { copy(current, original: showOriginal) }
            }
            .padding(.bottom, 20)
        }
        .padding(.horizontal, 28)
        .background(CallBackground())
        .preferredColorScheme(.dark)
        .sensoryFeedback(.impact(weight: .medium), trigger: controller.phase == .listening) { _, listening in listening }
        .sensoryFeedback(.success, trigger: copied) { _, copied in copied }
        .sensoryFeedback(.success, trigger: controller.current?.id) { _, id in id != nil }
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case .recents: RecentsView(onCopy: { controller.copy($0, original: false) }, onImport: transcribe)
                case .settings: SettingsView()
                }
            }
            .tint(Color(red: 0.949, green: 0.549, blue: 0.733))
        }
        .sheet(isPresented: $showingOnboarding) {
            OnboardingView()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            if !hasCompletedOnboarding, !isAutomatedTest {
                showingOnboarding = true
                return
            }
            guard autoStart, !controller.isRecording, controller.phase != .finishing else { return }
            Task { await controller.start(automatic: true) }
        }
        .onChange(of: hasCompletedOnboarding) { _, done in
            guard done, scenePhase == .active, autoStart, !controller.isRecording, controller.phase != .finishing else { return }
            Task { await controller.start(automatic: true) }
        }
        .onChange(of: controller.current?.id) { showOriginal = false }
        .onOpenURL(perform: transcribe)
    }

    private func transcribe(_ url: URL) {
        sheet = nil
        guard let copy = AudioImport.copy(url) else { return }
        Task {
            await controller.cancel()
            await controller.transcribe(copy)
        }
    }

    private func copy(_ item: Dictation, original: Bool) {
        controller.copy(item, original: original)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            copied = false
        }
    }
}

private struct CallBackground: View {
    var body: some View {
        LinearGradient(
            colors: [Color(white: 0.24), Color(white: 0.11), Color(white: 0.04)],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

private struct CallHeader: View {
    let controller: DictationController
    let copied: Bool

    var body: some View {
        VStack(spacing: 6) {
            Avatar(controller: controller)
                .padding(.bottom, 12)
            Text("Murmur")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(.white)
            status
                .font(.title3)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .animation(.smooth(duration: 0.2), value: controller.phase)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var status: some View {
        if copied, controller.phase == .idle || controller.phase == .done {
            Text("Copied")
        } else {
            switch controller.phase {
            case .starting:
                Text("Starting…")
            case .listening where controller.fromFile:
                Text("Transcribing file…")
            case .listening:
                TimelineView(.periodic(from: controller.startedAt, by: 1)) { context in
                    let seconds = max(0, Int(context.date.timeIntervalSince(controller.startedAt)))
                    Text(verbatim: String(format: "%d:%02d", seconds / 60, seconds % 60))
                        .monospacedDigit()
                }
            case .finishing:
                Text("Finishing…")
            case .idle, .done:
                idleStatus
            }
        }
    }

    @ViewBuilder
    private var idleStatus: some View {
        if let error = controller.errorMessage {
            if controller.needsMicrophoneAccess {
                Button(error) { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                    .foregroundStyle(.red)
            } else {
                Text(error).foregroundStyle(.red)
            }
        } else if case .failed(let reason) = controller.modelState {
            Text("Speech model failed: \(reason)").foregroundStyle(.red)
        } else if let current = controller.current {
            if controller.polishing === current {
                Text("Copied · polishing…")
            } else if current.polished != nil, controller.polishedCopied {
                Text("Polished and copied")
            } else if controller.polishFailed {
                Text("Copied · couldn't polish. Check your connection or API key.")
            } else {
                Text("Copied")
            }
        } else if controller.heardNothing {
            Text("Didn't catch that. Tap talk to try again.")
        } else {
            Text("Ready")
        }
    }
}

private struct Avatar: View {
    let controller: DictationController

    var body: some View {
        ZStack {
            Circle()
                .fill(.white.opacity(controller.isRecording ? 0.14 : 0))
                .scaleEffect(1 + CGFloat(controller.level) * 0.45)
                .animation(.easeOut(duration: 0.12), value: controller.level)
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.62), Color(white: 0.42)], startPoint: .top, endPoint: .bottom))
                .padding(10)
            Image(systemName: "waveform")
                .font(.system(size: 40, weight: .medium))
                .foregroundStyle(.white)
                .symbolEffect(.variableColor.iterative, isActive: controller.phase == .listening)
        }
        .frame(width: 112, height: 112)
        .accessibilityHidden(true)
    }
}

private struct Transcript: View {
    let controller: DictationController
    @Binding var showOriginal: Bool
    let onCopy: (Dictation) -> Void
    @State private var position = ScrollPosition(edge: .top)
    @State private var fades = EdgeFades(top: false, bottom: false)

    var body: some View {
        VStack(spacing: 12) {
            ScrollView {
                text
                    .font(.title2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(.vertical, 20)
            }
            .scrollPosition($position)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .defaultScrollAnchor(.top, for: .alignment)
            .scrollIndicators(.hidden)
            .onScrollGeometryChange(for: EdgeFades.self) { geometry in
                EdgeFades(
                    top: geometry.contentOffset.y > 1,
                    bottom: geometry.contentOffset.y + geometry.containerSize.height < geometry.contentSize.height - 1
                )
            } action: { _, fades in
                self.fades = fades
            }
            .mask(fades.mask)
            .onChange(of: controller.phase) { _, phase in
                if phase == .done { withAnimation(.smooth) { position.scrollTo(edge: .top) } }
            }
            .padding(.top, 16)
            .contentShape(Rectangle())
            .onTapGesture {
                if let current = controller.current, !controller.isRecording { onCopy(current) }
            }
            if !controller.isRecording, controller.phase != .finishing, let current = controller.current, current.polished != nil {
                Button(showOriginal ? "Show polished" : "Show original") { showOriginal.toggle() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private var text: some View {
        if controller.isRecording || controller.phase == .finishing {
            if controller.liveText.isEmpty {
                Text(controller.phase == .listening ? "Listening…" : "").foregroundStyle(.white.opacity(0.35))
            } else {
                Text(controller.liveText).foregroundStyle(.white)
            }
        } else if let current = controller.current {
            Text(showOriginal ? current.raw : current.text).foregroundStyle(.white)
        } else {
            Text("Tap talk and speak. Your words are on the clipboard the moment you end.")
                .foregroundStyle(.white.opacity(0.35))
        }
    }
}

private struct EdgeFades: Equatable {
    let top: Bool
    let bottom: Bool

    var mask: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [top ? .clear : .black, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: 32)
            Color.black
            LinearGradient(stops: bottom ? [
                .init(color: .black, location: 0),
                .init(color: .black.opacity(0.4), location: 0.55),
                .init(color: .clear, location: 0.8),
            ] : [.init(color: .black, location: 0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 64)
        }
    }
}

private struct CallControls: View {
    let controller: DictationController
    let copied: Bool
    @Binding var sheet: ContentView.Sheet?
    let onCopy: () -> Void
    @AppStorage(Preferences.polish, store: Preferences.store) private var polish = true
    @AppStorage(Preferences.polishModeKey, store: Preferences.store) private var polishMode = Preferences.PolishMode.auto.rawValue

    private var canPolish: Bool {
        polishMode == Preferences.PolishMode.onDevice.rawValue ? Polisher.onDeviceAvailable : controller.hasPolishKey || Polisher.onDeviceAvailable
    }

    private var polishActive: Bool {
        polishMode != Preferences.PolishMode.off.rawValue && canPolish
    }

    var body: some View {
        GlassEffectContainer(spacing: 24) {
            Grid(horizontalSpacing: 30, verticalSpacing: 22) {
                GridRow {
                    CallButton(title: "polish", systemImage: "sparkles", active: polishActive) {
                        if polishActive {
                            polishMode = Preferences.PolishMode.off.rawValue
                            polish = false
                        } else if controller.hasPolishKey || Polisher.onDeviceAvailable {
                            polishMode = Preferences.PolishMode.auto.rawValue
                            polish = true
                        } else {
                            sheet = .settings
                        }
                    }
                    CallButton(title: "recents", systemImage: "clock") { sheet = .recents }
                    CallButton(title: "settings", systemImage: "gearshape") { sheet = .settings }
                }
                GridRow {
                    CallButton(title: "discard", systemImage: "xmark") {
                        Task { await controller.cancel() }
                    }
                    .disabled(!controller.isRecording)
                    MainCallButton(controller: controller)
                    CallButton(title: copied ? "copied" : "copy", systemImage: copied ? "checkmark" : "doc.on.doc", action: onCopy)
                        .disabled(controller.current == nil || controller.isRecording)
                }
            }
        }
    }
}

private struct CallButton: View {
    let title: String
    let systemImage: String
    var active = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(active ? .black : .white.opacity(isEnabled ? 1 : 0.5))
                    .frame(width: 78, height: 78)
                    .background(active ? .white : .clear, in: .circle)
                    .glassEffect(.regular.interactive(isEnabled), in: .circle)
                Text(title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(isEnabled ? 1 : 0.65))
            }
        }
        .buttonStyle(.plain)
        .animation(.smooth(duration: 0.15), value: active)
        .accessibilityLabel(title.capitalized)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct MainCallButton: View {
    let controller: DictationController

    var body: some View {
        Button {
            Task { await controller.toggle() }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: controller.isRecording || controller.phase == .finishing ? "phone.down.fill" : "mic.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 78, height: 78)
                    .background(controller.isRecording || controller.phase == .finishing ? Color.red : Color.green, in: .circle)
                Text(controller.isRecording || controller.phase == .finishing ? "end" : "talk")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white)
            }
        }
        .buttonStyle(PressScale())
        .disabled(controller.phase == .finishing)
        .animation(.smooth(duration: 0.2), value: controller.isRecording)
        .accessibilityLabel(controller.phase == .finishing ? "Finishing" : controller.isRecording ? "End dictation" : "Start dictation")
    }
}

private struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .animation(.smooth(duration: 0.12), value: configuration.isPressed)
    }
}
