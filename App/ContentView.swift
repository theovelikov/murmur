import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @AppStorage(Preferences.autoStart, store: Preferences.store) private var autoStart = true
    @Query(sort: \Dictation.createdAt, order: .reverse) private var history: [Dictation]
    @State private var showSettings = false
    @State private var toast: String?
    private let controller = DictationController.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TranscriptCard(controller: controller) { copy($0) }
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        .listRowBackground(Color.clear)
                }
                if !earlier.isEmpty {
                    Section("Earlier") {
                        ForEach(earlier) { item in
                            HistoryRow(item: item)
                                .contentShape(Rectangle())
                                .onTapGesture { copy(item) }
                        }
                        .onDelete { offsets in
                            for index in offsets { modelContext.delete(earlier[index]) }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Murmur")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { showSettings = true }
                }
            }
            .safeAreaInset(edge: .bottom) {
                RecordBar(controller: controller)
            }
            .overlay(alignment: .top) {
                if let toast {
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.thinMaterial, in: Capsule())
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active, autoStart, !controller.isRecording, controller.phase != .finishing else { return }
            Task { await controller.start() }
        }
    }

    private var earlier: [Dictation] {
        history.filter { $0 !== controller.current }
    }

    private func copy(_ item: Dictation) {
        controller.copy(item)
        withAnimation { toast = "Copied" }
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation { toast = nil }
        }
    }
}

private struct TranscriptCard: View {
    let controller: DictationController
    let onCopy: (Dictation) -> Void
    @State private var showOriginal = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            status
            ModelBanner(state: controller.modelState)
            transcript
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
                .textSelection(.enabled)
                .animation(.easeOut(duration: 0.15), value: controller.liveText)
            if let error = controller.errorMessage {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .padding(18)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            if let current = controller.current, !controller.isRecording { onCopy(current) }
        }
        .onChange(of: controller.current?.id) { showOriginal = false }
    }

    @ViewBuilder
    private var transcript: some View {
        if controller.isRecording || controller.phase == .finishing {
            if controller.liveText.isEmpty {
                Text("Listening…").foregroundStyle(.tertiary)
            } else {
                Text(controller.liveText)
            }
        } else if let current = controller.current {
            Text(showOriginal ? current.raw : current.text)
        } else {
            Text("Tap the mic and talk. The text is on your clipboard the moment you stop.")
                .foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private var status: some View {
        HStack(spacing: 8) {
            switch controller.phase {
            case .starting, .listening:
                Chip(text: "Listening", systemImage: "waveform", tint: .red)
            case .finishing:
                Chip(text: "Finishing", systemImage: "ellipsis", tint: .orange)
            case .idle, .done:
                if let current = controller.current {
                    Chip(text: copiedLabel, systemImage: "doc.on.clipboard", tint: .green)
                    if controller.polishing === current {
                        Chip(text: "Polishing", systemImage: "sparkles", tint: .purple)
                    } else if current.polished != nil {
                        Button {
                            showOriginal.toggle()
                        } label: {
                            Chip(text: showOriginal ? "Original" : "Polished", systemImage: "sparkles", tint: .purple)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Spacer()
        }
    }

    private var copiedLabel: String {
        guard let latency = controller.copyLatency else { return "Copied" }
        let ms = Int(latency.components.attoseconds / 1_000_000_000_000_000) + Int(latency.components.seconds) * 1000
        return "Copied in \(ms) ms"
    }
}

private struct ModelBanner: View {
    let state: SpeechEngine.ModelState

    var body: some View {
        switch state {
        case .downloading(let fraction):
            ProgressView(value: fraction) {
                Text("Downloading the speech model, one time only")
            }
            .font(.footnote)
        case .loading:
            Label("Loading the speech model", systemImage: "cpu")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .failed(let reason):
            Label("Speech model failed to load: \(reason)", systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.red)
        case .idle, .ready:
            EmptyView()
        }
    }
}

private struct Chip: View {
    let text: String
    let systemImage: String
    let tint: Color

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(tint)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

private struct HistoryRow: View {
    let item: Dictation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.text)
                .lineLimit(3)
            HStack(spacing: 6) {
                Text(item.createdAt, format: .relative(presentation: .named))
                if item.polished != nil {
                    Image(systemName: "sparkles")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

private struct RecordBar: View {
    let controller: DictationController

    var body: some View {
        HStack {
            Spacer()
            Button {
                Task { await controller.toggle() }
            } label: {
                ZStack {
                    Circle()
                        .fill(controller.isRecording ? Color.red.opacity(0.22) : Color.clear)
                        .frame(width: 112, height: 112)
                        .scaleEffect(controller.isRecording ? 0.8 + CGFloat(controller.level) * 0.35 : 0.8)
                        .animation(.easeOut(duration: 0.08), value: controller.level)
                    Circle()
                        .fill(controller.isRecording ? Color.red : Color.accentColor)
                        .frame(width: 80, height: 80)
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                    Image(systemName: controller.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
            .buttonStyle(.plain)
            .disabled(controller.phase == .finishing)
            .accessibilityLabel(controller.isRecording ? "Stop dictation" : "Start dictation")
            .overlay(alignment: .trailing) {
                if controller.isRecording {
                    Button("Discard", systemImage: "xmark") {
                        Task { await controller.cancel() }
                    }
                    .labelStyle(.iconOnly)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .background(.thinMaterial, in: Circle())
                    .offset(x: 72)
                }
            }
            Spacer()
        }
        .padding(.top, 4)
        .padding(.bottom, 8)
        .background(.bar)
    }
}
