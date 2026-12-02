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
        if let test = UserDefaults.standard.string(forKey: "MURMUR_DRAWER_TEST") {
            Self.prepareDrawerTest(test)
        }
        controller.warmUp()
        LiveActivity.endLeftovers()
        MicRelease.observe(as: .app) {
            guard controller.isRecording else { return }
            Task { await controller.stop() }
        }
    }

    private static func prepareDrawerTest(_ name: String) {
        guard name != "off" else {
            Preferences.store.removeObject(forKey: Preferences.drawerTestAudio)
            Diagnostics.log("drawer test off")
            return
        }
        let target = AppGroup.container.appending(path: name)
        try? FileManager.default.removeItem(at: target)
        do {
            try FileManager.default.copyItem(at: URL.documentsDirectory.appending(path: name), to: target)
            Preferences.store.set(name, forKey: Preferences.drawerTestAudio)
            Diagnostics.log("drawer test audio ready: \(name)")
        } catch {
            Diagnostics.log("drawer test copy failed: \(Diagnostics.describe(error))")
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
