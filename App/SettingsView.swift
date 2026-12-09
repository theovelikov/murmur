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
    @State private var keyRejected = Preferences.polishKeyRejected
    @State private var showingSetupGuide = false
    @State private var showingPrivacyPolicy = false
    @State private var clearedDiagnostics = false
    @AppStorage(LearnedWords.enabledKey, store: Preferences.store) private var learn = true
    @State private var learned = LearnedWords.entries

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "Murmur \(short) (\(build))"
    }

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
                    SecureField("Anthropic API key (Optional)", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: apiKey) {
                            Keychain.save(apiKey: apiKey)
                            keyRejected = false
                        }
                } header: {
                    Text("Text Polish")
                } footer: {
                    Text(keyRejected && !apiKey.isEmpty ? Preferences.polishKeyRejectedMessage : apiKey.isEmpty ? "Murmur works 100% offline out of the box using on-device models (and Apple Intelligence when available). Optionally add your own Anthropic API key for Claude Haiku polish." : "Speech streams live on this iPhone, then Claude Haiku cleans up mishearings, stumbles, and punctuation in place.")
                }
                Section {
                    TextField("Names, jargon, product names", text: $vocabulary, axis: .vertical)
                        .lineLimit(3...8)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    NavigationLink {
                        SnippetsView()
                    } label: {
                        Label("Snippets", systemImage: "text.badge.plus")
                    }
                } header: {
                    Text("Words Murmur should know")
                } footer: {
                    Text("One per line or separated by commas. Murmur already knows common developer terms and over 1,600 brand names; add your own names, hosts, and project words here.")
                }
                Section {
                    Toggle("Learn from my corrections", isOn: $learn)
                    ForEach(learned, id: \.self) { entry in
                        Text(TermCasing.parse(entry).term)
                    }
                    .onDelete { offsets in
                        offsets.map { learned[$0] }.forEach(LearnedWords.forget)
                        learned = LearnedWords.entries
                    }
                    if !learned.isEmpty {
                        Button("Forget All Learned Words", role: .destructive) {
                            LearnedWords.forgetAll()
                            learned = []
                        }
                    }
                } header: {
                    Text("Learned words")
                } footer: {
                    Text("When you fix a name or term Murmur typed, Murmur remembers how to spell it. Learned words stay on this iPhone. If you add a Claude key, they go with your text as spelling hints.")
                }
                Section {
                    Button {
                        showingSetupGuide = true
                    } label: {
                        Label("Keyboard setup guide", systemImage: "checklist")
                    }
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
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
                    Button {
                        showingPrivacyPolicy = true
                    } label: {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }
                    Toggle("Save recent recordings for debugging", isOn: $saveDiagnosticAudio)
                    Button(role: .destructive) {
                        Diagnostics.clearAll()
                        clearedDiagnostics = true
                    } label: {
                        Text(clearedDiagnostics ? "Diagnostic Data Cleared" : "Clear Local Diagnostic Data")
                    }
                } header: {
                    Text("Privacy & Diagnostics")
                } footer: {
                    Text("Speech recognition runs 100% on this iPhone. Full Access is only used for the microphone and optional Claude polish when you enter an API key. Diagnostic recording is off by default and only keeps the last 12 clips locally on device.\n\n\(appVersion)")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingSetupGuide) {
                OnboardingView()
            }
            .sheet(isPresented: $showingPrivacyPolicy) {
                PrivacyPolicyView()
            }
        }
    }
}
