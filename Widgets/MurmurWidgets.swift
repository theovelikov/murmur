import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct MurmurWidgets: WidgetBundle {
    var body: some Widget {
        DictateControl()
        DictationLiveActivity()
    }
}

struct DictateControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.theovelikov.murmur.dictate") {
            ControlWidgetButton(action: ToggleDictationIntent()) {
                Label("Dictate", systemImage: "waveform")
            }
        }
        .displayName("Dictate")
        .description("Press to talk, press again to put the text on your clipboard.")
    }
}

struct DictationLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DictationActivity.self) { context in
            LockScreenView(state: context.state)
                .padding(16)
                .activityBackgroundTint(.black.opacity(0.75))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PhaseIcon(phase: context.state.phase)
                        .font(.title2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.phase == .listening {
                        StopButton()
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.state.text.isEmpty ? context.state.phase.title : context.state.text)
                        .font(.callout)
                        .lineLimit(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                PhaseIcon(phase: context.state.phase)
            } compactTrailing: {
                Text(context.state.phase.shortTitle)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(context.state.phase.tint)
            } minimal: {
                PhaseIcon(phase: context.state.phase)
            }
        }
    }
}

private struct LockScreenView: View {
    let state: DictationActivity.ContentState

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            PhaseIcon(phase: state.phase)
                .font(.title2)
            VStack(alignment: .leading, spacing: 4) {
                Text(state.phase.title)
                    .font(.headline)
                    .foregroundStyle(.white)
                if !state.text.isEmpty {
                    Text(state.text)
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(3)
                }
            }
            Spacer()
            if state.phase == .listening {
                StopButton()
            }
        }
    }
}

private struct StopButton: View {
    var body: some View {
        Button(intent: ToggleDictationIntent()) {
            Image(systemName: "stop.fill")
                .font(.title3)
        }
        .tint(.red)
        .accessibilityLabel("Stop dictation")
    }
}

private struct PhaseIcon: View {
    let phase: DictationActivity.Phase

    var body: some View {
        Image(systemName: phase.systemImage)
            .foregroundStyle(phase.tint)
            .symbolEffect(.variableColor.iterative, isActive: phase == .listening)
    }
}

private extension DictationActivity.Phase {
    var title: String {
        switch self {
        case .listening: "Listening"
        case .copied: "Copied to clipboard"
        case .polished: "Polished and copied"
        case .failed: "Dictation failed"
        }
    }

    var shortTitle: String {
        switch self {
        case .listening: "Rec"
        case .copied: "Copied"
        case .polished: "Copied"
        case .failed: "Error"
        }
    }

    var systemImage: String {
        switch self {
        case .listening: "waveform"
        case .copied: "doc.on.clipboard.fill"
        case .polished: "sparkles"
        case .failed: "exclamationmark.triangle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .listening: .red
        case .copied: .green
        case .polished: .purple
        case .failed: .yellow
        }
    }
}
