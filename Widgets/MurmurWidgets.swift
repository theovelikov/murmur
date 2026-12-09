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
        .description("Press to dictate without leaving your app. Press again and the text is on your clipboard.")
    }
}

private let pink = Color(red: 0.949, green: 0.549, blue: 0.733)

struct DictationLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DictationActivity.self) { context in
            HStack(spacing: 14) {
                PhaseIcon(phase: context.state.phase)
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(context.state))
                        .font(.headline)
                    Detail(state: context.state)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if context.state.phase == .listening {
                    StopButton()
                }
            }
            .padding(16)
            .activityBackgroundTint(Color.black.opacity(0.75))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PhaseIcon(phase: context.state.phase)
                        .font(.title2)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(title(context.state))
                            .font(.headline)
                        Detail(state: context.state)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.phase == .listening {
                        StopButton()
                    }
                }
            } compactLeading: {
                PhaseIcon(phase: context.state.phase)
            } compactTrailing: {
                if context.state.phase == .listening {
                    Elapsed(since: context.state.startedAt)
                        .frame(width: 44)
                } else {
                    Text(context.state.phase == .heardNothing || context.state.phase == .failed ? "" : "Copied")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(pink)
                }
            } minimal: {
                PhaseIcon(phase: context.state.phase)
            }
            .keylineTint(pink)
        }
    }

    private func title(_ state: DictationActivity.ContentState) -> String {
        switch state.phase {
        case .listening: "Listening"
        case .finishing: "Finishing…"
        case .copied: "Copied"
        case .polished: "Polished and copied"
        case .heardNothing: "Didn't catch that"
        case .failed: "Dictation stopped"
        }
    }
}

private struct Detail: View {
    let state: DictationActivity.ContentState

    var body: some View {
        switch state.phase {
        case .listening:
            Elapsed(since: state.startedAt)
        case .finishing:
            Text("Getting your last words")
        case .copied, .polished:
            Text("\(state.words) word\(state.words == 1 ? "" : "s") · paste anywhere")
        case .heardNothing:
            Text("Try again a little louder")
        case .failed:
            Text("Open Murmur to see why")
        }
    }
}

private struct Elapsed: View {
    let since: Date

    var body: some View {
        Text(timerInterval: since...Date.distantFuture, countsDown: false)
            .monospacedDigit()
    }
}

private struct PhaseIcon: View {
    let phase: DictationActivity.Phase

    var body: some View {
        switch phase {
        case .listening, .finishing:
            Image(systemName: "waveform")
                .foregroundStyle(pink)
                .symbolEffect(.variableColor.iterative, isActive: phase == .listening)
        case .copied, .polished:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(pink)
        case .heardNothing, .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.secondary)
        }
    }
}

private struct StopButton: View {
    var body: some View {
        Button(intent: ToggleDictationIntent()) {
            Image(systemName: "stop.fill")
                .font(.title3)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Color.red, in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Stop dictation")
    }
}
