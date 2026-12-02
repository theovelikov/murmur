import AppIntents
import SwiftUI
import WidgetKit

@main
struct MurmurWidgets: WidgetBundle {
    var body: some Widget {
        DictateControl()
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
