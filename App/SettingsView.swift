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
    @AppStorage(Preferences.vocabulary, store: Preferences.store) private var vocabulary = ""
    @State private var apiKey = Keychain.apiKey ?? ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Start listening when Murmur opens", isOn: $autoStart)
                }
                Section {
                    Toggle("Polish with Claude after copying", isOn: Binding(get: { polish && !apiKey.isEmpty }, set: { polish = $0 }))
                        .disabled(apiKey.isEmpty)
                    SecureField("Anthropic API key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: apiKey) { Keychain.save(apiKey: apiKey) }
                } footer: {
                    Text(apiKey.isEmpty ? "Add an Anthropic API key to turn on polish. Speech still becomes text on this iPhone, even offline." : "Speech becomes text on this iPhone, even offline. With a key, Claude then cleans up tech terms and punctuation and swaps the result onto your clipboard.")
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
