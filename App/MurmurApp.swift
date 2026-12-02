import AppIntents
import SwiftData
import SwiftUI

@main
struct MurmurApp: App {
    private let container: ModelContainer

    init() {
        container = try! ModelContainer(for: Dictation.self)
        let controller = DictationController.shared
        controller.container = container
        if let path = UserDefaults.standard.string(forKey: "MURMUR_AUDIO_FILE") {
            let url = URL(fileURLWithPath: path, relativeTo: .documentsDirectory)
            controller.makeSource = {
                FileSource(url: url) { @MainActor in
                    await controller.stop()
                    print("murmur copied in", controller.copyLatency ?? .zero, ":", controller.liveText)
                }
            }
        }
        controller.warmUp()
        LiveActivity.endLeftovers()
        MicRelease.observe {
            guard controller.isRecording else { return }
            Task { await controller.stop() }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(container)
    }
}

struct MurmurShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleDictationIntent(),
            phrases: ["Dictate with \(.applicationName)", "Start \(.applicationName)"],
            shortTitle: "Dictate",
            systemImageName: "waveform"
        )
    }
}
