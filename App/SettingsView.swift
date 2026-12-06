import SwiftUI

private struct InstructionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title.foregroundStyle(.secondary)
        } icon: {
            configuration.icon.foregroundStyle(.secondary)
        }
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Preferences.autoStart, store: Preferences.store) private var autoStart = true
    @AppStorage(Preferences.polish, store: Preferences.store) private var polish = true
    @AppStorage(Preferences.polishModeKey, store: Preferences.store) private var polishMode = Preferences.PolishMode.auto.rawValue
    @AppStorage(Preferences.speechBackendKey, store: Preferences.store) private var speechBackend = Preferences.SpeechBackend.parakeet.rawValue
    @AppStorage(Preferences.saveDiagnosticAudioKey, store: Preferences.store) private var saveDiagnosticAudio = false
    @AppStorage(Preferences.vocabulary, store: Preferences.store) private var vocabulary = ""
    @State private var apiKey = Keychain.apiKey ?? ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Start listening when Murmur opens", isOn: $autoStart)
                    Picker("Speech engine", selection: $speechBackend) {
                        ForEach(Preferences.SpeechBackend.allCases) { backend in
                            Text(backend.label).tag(backend.rawValue)
                        }
                    }
                }
                Section {
                    Picker("Polish", selection: $polishMode) {
                        ForEach(Preferences.PolishMode.allCases) { mode in
                            Text(mode.label).tag(mode.rawValue)
                        }
                    }
                    .onChange(of: polishMode) { _, mode in
                        polish = mode != Preferences.PolishMode.off.rawValue
                    }
                    SecureField("Anthropic API key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: apiKey) { Keychain.save(apiKey: apiKey) }
                } footer: {
                    Text(apiKey.isEmpty ? "Without an API key, Murmur polishes on-device with Apple Intelligence when available. Add an Anthropic API key for Claude polish." : "Speech streams live on this iPhone, then Claude (or Apple Intelligence offline) cleans up mishearings, stumbles, and punctuation in place.")
                }
                Section {
                    TextField("Names, jargon, product names", text: $vocabulary, axis: .vertical)
                        .lineLimit(3...8)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Words Murmur should know")
                } footer: {
                    Text("One per line or separated by commas. Murmur already knows about 125 common developer terms; add your own names, hosts and project words here.")
                }
                Section {
                    Button {
                        UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
                    } label: {
                        Label("Turn on the Murmur keyboard", systemImage: "keyboard")
                    }
                    Group {
                        Label("Action Button › Controls › Dictate", systemImage: "button.vertical.right.press")
                        Label("Control Center › Add a Control › Dictate", systemImage: "switch.2")
                    }
                    .labelStyle(InstructionLabelStyle())
                } header: {
                    Text("Dictate from any app")
                } footer: {
                    Text("For the keyboard, open Keyboards and turn on Murmur and Allow Full Access. It listens as soon as you switch to it; tap when done.")
                }
                Section {
                    Toggle("Save recent recordings for debugging", isOn: $saveDiagnosticAudio)
                } header: {
                    Text("Privacy & Diagnostics")
                } footer: {
                    Text("Speech recognition runs 100% on this iPhone. Full Access is only used for the microphone and optional Claude polish when you enter an API key. Diagnostic recording is off by default and only keeps the last 12 clips locally on device.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
