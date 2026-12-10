import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Preferences.autoStart, store: Preferences.store) private var autoStart = true
    @AppStorage(Preferences.polish, store: Preferences.store) private var polish = true
    @AppStorage(Preferences.polishModeKey, store: Preferences.store) private var polishMode = Preferences.PolishMode.auto.rawValue
    @AppStorage(Preferences.speechBackendKey, store: Preferences.store) private var speechBackend = Preferences.SpeechBackend.parakeet.rawValue
    @AppStorage(Preferences.saveDiagnosticAudioKey, store: Preferences.store) private var saveDiagnosticAudio = false
    @AppStorage(Preferences.onlyMyVoiceKey, store: Preferences.store) private var onlyMyVoice = true
    @AppStorage(Preferences.vocabulary, store: Preferences.store) private var vocabulary = ""
    @State private var apiKey = Keychain.apiKey ?? ""
    @State private var keyRejected = Preferences.polishKeyRejected
    @State private var showingSetupGuide = false
    @State private var showingPrivacyPolicy = false
    @State private var clearedDiagnostics = false
    @State private var snippetCount = Snippets.saved.count
    @State private var learnedCount = LearnedWords.entries.count

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "Murmur \(short) (\(build))"
    }

    private var polishFooter: String {
        if keyRejected && !apiKey.isEmpty { return Preferences.polishKeyRejectedMessage }
        if polishMode == Preferences.PolishMode.off.rawValue { return "Murmur copies exactly what it heard." }
        if !apiKey.isEmpty && polishMode == Preferences.PolishMode.auto.rawValue {
            return "Claude fixes punctuation, filler words and misheard terms. Only the text is sent, never your voice."
        }
        if Polisher.onDeviceAvailable {
            return "Apple Intelligence fixes punctuation and filler words on this iPhone. Add an Anthropic API key to use Claude, which catches more."
        }
        return "Polish needs Apple Intelligence or an Anthropic API key. Without either, Murmur copies exactly what it heard."
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Start listening when Murmur opens", isOn: $autoStart)
                    Toggle("Only type my voice", isOn: $onlyMyVoice)
                } footer: {
                    Text("After your first few dictations, Murmur knows your voice and skips videos, music and TV playing nearby.")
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
                    SecureField("Anthropic API key (optional)", text: $apiKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onChange(of: apiKey) {
                            Keychain.save(apiKey: apiKey)
                            keyRejected = false
                        }
                } footer: {
                    Text(polishFooter)
                }
                Section {
                    NavigationLink {
                        VocabularyView()
                    } label: {
                        Counted(title: "Names and Terms", systemImage: "character.book.closed", count: Preferences.vocabularyTerms(vocabulary).count)
                    }
                    NavigationLink {
                        SnippetsView()
                    } label: {
                        Counted(title: "Snippets", systemImage: "text.badge.plus", count: snippetCount)
                    }
                    NavigationLink {
                        LearnedWordsView()
                    } label: {
                        Counted(title: "Learned Words", systemImage: "wand.and.sparkles", count: learnedCount)
                    }
                } header: {
                    Text("Your Words")
                } footer: {
                    Text("Murmur spells your names the way you do and types a snippet when you say its phrase.")
                }
                Section {
                    HowTo(title: "Action Button", detail: "Settings › Action Button › Controls › Dictate", systemImage: "button.vertical.right.press")
                    HowTo(title: "Control Center", detail: "Swipe down › Add a Control › Dictate", systemImage: "switch.2")
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        LabeledContent {
                            Image(systemName: "arrow.up.forward")
                                .foregroundStyle(.secondary)
                        } label: {
                            HowTo(title: "Keyboard", detail: "Keyboards › Murmur › Allow Full Access", systemImage: "keyboard")
                        }
                    }
                    Button("Setup Guide") { showingSetupGuide = true }
                } header: {
                    Text("Dictate from any app")
                } footer: {
                    Text("Press once to talk and again to stop. Your words are on the clipboard, ready to paste.")
                }
                Section {
                    Button("Privacy Policy") { showingPrivacyPolicy = true }
                    Toggle("Keep recordings for debugging", isOn: $saveDiagnosticAudio)
                    Button(clearedDiagnostics ? "Debug Data Cleared" : "Clear Debug Data", role: .destructive) {
                        Diagnostics.clearAll()
                        clearedDiagnostics = true
                    }
                    .disabled(clearedDiagnostics)
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("Speech is recognized on this iPhone. Debug recordings stay off unless you turn them on, and only the last 12 are kept, on this iPhone.")
                }
                Section {
                    Picker("Speech engine", selection: $speechBackend) {
                        ForEach(Preferences.SpeechBackend.allCases) { backend in
                            Text(backend.label).tag(backend.rawValue)
                        }
                    }
                } header: {
                    Text("Advanced")
                } footer: {
                    Text(appVersion)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                snippetCount = Snippets.saved.count
                learnedCount = LearnedWords.entries.count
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

private struct HowTo: View {
    let title: String
    let detail: String
    let systemImage: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(.tint)
        }
    }
}

private struct Counted: View {
    let title: String
    let systemImage: String
    let count: Int

    var body: some View {
        LabeledContent {
            if count > 0 { Text(count, format: .number) }
        } label: {
            Label(title, systemImage: systemImage)
        }
    }
}

private struct VocabularyView: View {
    @AppStorage(Preferences.vocabulary, store: Preferences.store) private var vocabulary = ""

    var body: some View {
        Form {
            Section {
                TextField("Names, jargon, product names", text: $vocabulary, axis: .vertical)
                    .lineLimit(8...)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } footer: {
                Text("One per line or separated by commas. Murmur already knows common developer terms and over 1,600 brands, so add the names, hosts and project words only you use.")
            }
        }
        .navigationTitle("Names and Terms")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LearnedWordsView: View {
    @AppStorage(LearnedWords.enabledKey, store: Preferences.store) private var learn = true
    @State private var learned = LearnedWords.entries

    var body: some View {
        Form {
            Section {
                Toggle("Learn from my corrections", isOn: $learn)
            } footer: {
                Text("When you fix a name Murmur typed, in Recents or where you dictated it, Murmur remembers the spelling. Learned words stay on this iPhone. With a Claude key, they go along with your text as spelling hints.")
            }
            if !learned.isEmpty {
                Section {
                    ForEach(learned, id: \.self) { entry in
                        Text(TermCasing.parse(entry).term)
                    }
                    .onDelete { offsets in
                        offsets.map { learned[$0] }.forEach(LearnedWords.forget)
                        learned = LearnedWords.entries
                    }
                }
                Section {
                    Button("Forget All Learned Words", role: .destructive) {
                        LearnedWords.forgetAll()
                        learned = []
                    }
                }
            }
        }
        .navigationTitle("Learned Words")
        .navigationBarTitleDisplayMode(.inline)
    }
}
