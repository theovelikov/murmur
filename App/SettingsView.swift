import SwiftUI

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
                    Toggle("Polish with Claude after copying", isOn: $polish)
                    SecureField("Anthropic API key", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: apiKey) { Keychain.save(apiKey: apiKey) }
                } footer: {
                    Text("Speech is turned into text on this iPhone and copied the moment you stop, even offline. When you're online, Claude then fixes misheard tech terms, punctuation and fillers in about a second and swaps the clean version onto your clipboard, unless you've copied something else since. The key stays in this iPhone's Keychain.")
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
                Section("Dictate from any app") {
                    Label("Keyboard: Settings › Apps › Murmur › Keyboards, turn on Murmur and Allow Full Access. Switch to it with the globe key; it starts listening right away, tap to stop.", systemImage: "keyboard")
                    Label("Action Button: Settings › Action Button › Controls › Dictate", systemImage: "button.vertical.right.press")
                    Label("Control Center: edit, Add a Control, Murmur › Dictate", systemImage: "switch.2")
                    Label("Press once to open Murmur listening, again to stop, then paste.", systemImage: "doc.on.clipboard")
                }
                .font(.subheadline)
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
