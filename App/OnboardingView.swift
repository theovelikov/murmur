import AVFoundation
import SwiftUI

struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Preferences.hasCompletedOnboardingKey, store: Preferences.store) private var hasCompletedOnboarding = false
    @State private var micGranted = AVAudioApplication.shared.recordPermission == .granted
    @State private var showingPrivacy = false

    private let accent = Color(red: 0.949, green: 0.549, blue: 0.733)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 12) {
                        ZStack {
                            Circle()
                                .fill(accent.opacity(0.18))
                                .frame(width: 84, height: 84)
                            Image(systemName: "waveform")
                                .font(.system(size: 36, weight: .semibold))
                                .foregroundStyle(accent)
                        }
                        .padding(.top, 16)
                        Text("Welcome to Murmur")
                            .font(.largeTitle.weight(.bold))
                            .multilineTextAlignment(.center)
                        Text("Talk, and clean text lands on your clipboard. Your voice never leaves your iPhone.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                    }

                    VStack(spacing: 14) {
                        SetupStepCard(
                            number: "1",
                            title: "Allow Microphone",
                            detail: "Murmur transcribes your voice locally on this iPhone. Audio never leaves your device.",
                            accent: accent
                        ) {
                            if micGranted {
                                Label("Allowed", systemImage: "checkmark.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.green)
                            } else {
                                Button("Allow") {
                                    Task {
                                        let granted = await AVAudioApplication.requestRecordPermission()
                                        micGranted = granted
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(accent)
                                .controlSize(.small)
                            }
                        }

                        SetupStepCard(
                            number: "2",
                            title: "Dictate From Any App",
                            detail: "Add Dictate to your Action Button (Settings › Action Button › Controls) or to Control Center. Press to talk, press again, then paste.",
                            accent: accent
                        ) {
                            Image(systemName: "button.vertical.right.press")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                        }

                        SetupStepCard(
                            number: "3",
                            title: "Use the Keyboard",
                            detail: "Optional. Turn on Murmur in Keyboards and allow Full Access so it can use the microphone. It listens the moment you switch to it.",
                            accent: accent
                        ) {
                            Button("Open Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .buttonStyle(.bordered)
                            .tint(accent)
                            .controlSize(.small)
                        }
                    }

                    Button {
                        hasCompletedOnboarding = true
                        dismiss()
                    } label: {
                        Text("Start Dictating")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                    .foregroundStyle(.black)
                    .padding(.top, 4)

                    Button("Privacy Policy") {
                        showingPrivacy = true
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 16)
                }
                .padding(.horizontal, 20)
            }
            .background(Color(white: 0.08).ignoresSafeArea())
            .preferredColorScheme(.dark)
            .sheet(isPresented: $showingPrivacy) {
                PrivacyPolicyView()
            }
        }
        .interactiveDismissDisabled(!hasCompletedOnboarding)
    }
}

private struct SetupStepCard<Accessory: View>: View {
    let number: String
    let title: String
    let detail: String
    let accent: Color
    @ViewBuilder let accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text(number)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.black)
                .frame(width: 26, height: 26)
                .background(accent, in: .circle)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center) {
                    Text(title)
                        .font(.headline)
                    Spacer(minLength: 8)
                    accessory()
                }
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(Color(white: 0.14), in: .rect(cornerRadius: 16))
    }
}

struct PrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Your voice stays on your iPhone.")
                        .font(.title3.weight(.semibold))
                    section(
                        "On-Device Speech Recognition",
                        "Murmur runs speech recognition locally on your iPhone using bundled on-device models (or optionally Apple's on-device Speech framework). Audio is never uploaded to Murmur servers."
                    )
                    section(
                        "Why the Keyboard Requests Full Access",
                        "iOS requires Allow Full Access for a keyboard extension to access the microphone, share your personal vocabulary with the main app, and optionally connect to the cleanup API if you enter your own API key. Murmur never logs keystrokes or transmits anything you type on other keyboards."
                    )
                    section(
                        "Optional Cloud Polish (Bring Your Own Key)",
                        "By default, text cleanup runs locally on your iPhone when Apple Intelligence is available. If you choose to enter your own Anthropic API key in Settings, the dictated text of each recording, with the spelling hints described below, is sent directly from your iPhone to Anthropic to fix punctuation and mishearings."
                    )
                    section(
                        "Learned Words and Snippets",
                        "When you fix a name or term Murmur typed, Murmur compares its text with yours on this iPhone and remembers the new spelling. Learned words and snippets are stored only on this iPhone, can be seen and deleted in Settings, and learning can be turned off."
                    )
                    section(
                        "Where You're Typing",
                        "In chat apps, iOS gives keyboards the names of the people in the conversation. Murmur uses them only to spell those names correctly. If you entered your own Anthropic API key, those names and your learned words are sent along with the dictated text as spelling hints; otherwise nothing leaves your iPhone."
                    )
                    section(
                        "No Tracking or Analytics",
                        "Murmur contains zero third-party analytics, ad SDKs, or user tracking. Diagnostic recording is off by default and only stores clips locally on your device if you explicitly turn it on in Settings."
                    )
                }
                .padding(20)
            }
            .navigationTitle("Privacy Policy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
            Text(body)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}
