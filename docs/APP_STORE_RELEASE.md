# Murmur — App Store & TestFlight Release Playbook

## 1. Pre-Submission Automated Verification
Run the full release verification & archive validation script:
```bash
bash scripts/archive-release.sh
```
This runs:
- Full benchmark (`scripts/eval/benchmark.sh --full`): 94+ Swift unit & lifecycle tests, 8 WebAudioSource JS state-machine tests, 2,720 phrase & 647 FLEURS checks, 12 pure-noise scenes, 6 real iPhone clips, all 636 noisy/whisper clips, first-word latency, and static App Store checks.
- Release archive (`build/Murmur.xcarchive`) and structural validation of all 4 bundles (`Murmur.app`, `MurmurKeyboard.appex`, `MurmurMessages.appex`, `MurmurWidgets.appex`) + `PrivacyInfo.xcprivacy` + `BrandCasing.txt` + `DeveloperTerms.txt` + `MurmurModels.framework`.

To refresh proper nouns from `simple-icons` and `cspell-dicts`:
```bash
python3 scripts/sync-proper-nouns.py
```

---

## 2. Signing & Upload to App Store Connect / TestFlight
Before uploading to App Store Connect:
1. Open `Murmur.xcodeproj` in Xcode.
2. In **Signing & Capabilities** for all 5 targets (`Murmur`, `MurmurKeyboard`, `MurmurMessages`, `MurmurWidgets`, `MurmurModels`), switch from Manual (`Murmur Dev`) to **Automatically manage signing** (or select your **Apple Distribution** certificate & App Store provisioning profiles for `group.com.theovelikov.murmur`).
3. Deployment target is **iOS 26.0**; the one iOS 27 API (`allowedExecutionTargets`) is gated with `@available`.
4. Bump `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` as needed.
5. **Product → Archive** (or `open build/Murmur.xcarchive`) → **Distribute App → App Store Connect**.

---

## 3. App Store Connect Metadata (Copy-Paste Ready)

- **Name:** Murmur — Voice Keyboard
- **Subtitle:** Private on-device voice-to-text
- **Primary Category:** Productivity (Secondary: Utilities)
- **Promotional Text:**
  > Dictate anywhere on iPhone with a fast, private voice-to-text keyboard that runs 100% on-device — even in a whisper.
- **Description:**
  > Murmur is a voice-first iOS keyboard and dictation app built for speed, accuracy, and privacy.
  >
  > • 100% On-Device Speech Recognition — Powered by bundled neural speech models running directly on your iPhone. No account required and audio never leaves your device.
  > • Dictate in Any App — Switch to the Murmur keyboard in Messages, Mail, Notes, Slack, or anywhere you type. Words stream live as you speak.
  > • Works in a Whisper & Rejects Background Noise — Engineered to hear quiet speech while ignoring background chatter, cafe noise, and traffic.
  > • Smart Formatting & 1,600+ Built-in Brands & Dev Terms — Automatic punctuation, numbers, lists, times, emails, URLs, and accurate spelling for everyday apps and technical vocabulary. Add your own custom words in Settings.
  > • Optional Text Polish — Works offline with Apple Intelligence when available, or optionally bring your own Anthropic API key for instant cloud polish.
  > • Action Button & Control Center — Press once to dictate without leaving the app you're in, press again (or tap Stop in the Dynamic Island) and the text is on your clipboard.
  > • Knows Where You're Typing — Chat messages stay casual, search boxes skip the period, code tools get technical terms right.
  > • Learns Your Words — Fix a name once and Murmur spells it right next time. Learning stays on your iPhone.
  > • Snippets — Say "my address" or "my calendar link" and Murmur types the text you saved.
  > • Transcribe Voice Memos — Share an audio file to Murmur and get the text in seconds.
- **Keywords:**
  > voice to text,dictation,speech to text,voice keyboard,whisper,private dictation,offline speech,transcription,keyboard

---

## 4. App Privacy Nutrition Label (App Store Connect)
- **Do you or your third-party partners collect data from this app?**
  - **No, we do not collect data from this app.**
  - *(Rationale: Speech recognition runs 100% on-device. Diagnostic recording is OFF by default and stays local. If a user voluntarily enters their own personal Anthropic API key, data is sent directly by the user's device to their own Anthropic account; Murmur operates no server and collects no user data, analytics, or identifiers.)*
- **Privacy Policy URL:** https://theovelikov.github.io/murmur/privacy.html (GitHub Pages serves `docs/` from `master`).
- **Support URL:** https://github.com/theovelikov/murmur/issues

---

## 5. App Review Notes (Copy-Paste into App Store Connect)
> **How to test Murmur (no login or API key required):**
> 1. Launch Murmur and tap **Allow** on the microphone prompt, then tap **Open Settings** → **Keyboards** → enable **Murmur** and **Allow Full Access**.
> 2. Open any app with a text field (e.g., Notes or Messages), tap the globe key to switch to **Murmur**, and speak. Murmur starts listening automatically and types words live on-device. Tap the wave card when done.
> 3. Murmur works 100% offline out of the box — the Anthropic API key field in Settings is completely optional.
>
> **Why `RequestsOpenAccess` (Allow Full Access) is enabled on `MurmurKeyboard`:**
> - Required by iOS so the keyboard extension can access the microphone to perform on-device dictation, read the user's custom vocabulary stored in the shared App Group, and optionally call the user's own Anthropic API key if they choose to configure one. Murmur never logs keystrokes or transmits audio.
>
> **Why `UIBackgroundModes: audio` is enabled on the main app:**
> - The Dictate control (Action Button, Control Center, Shortcuts) is an `AudioRecordingIntent`: it records in the background so the user stays in the app they are typing in. A Live Activity starts with every recording and shows the elapsed time and a Stop button in the Dynamic Island and on the Lock Screen. When the user stops, the text is placed on the clipboard and the Live Activity shows "Copied" with a word count (never the dictated text) for 4 seconds, then ends.
>
> **To test background dictation:** Settings › Action Button › Controls › Dictate (or Control Center › Add a Control › Dictate). Open Notes, press the control, speak, tap Stop in the Dynamic Island, then paste.
