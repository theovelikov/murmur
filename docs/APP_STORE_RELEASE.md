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
The archive is built with the development profiles; the export re-signs it for the App Store with the App Store Connect API key, so Xcode needs no signed-in account.

1. Bump `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in `project.yml` for every upload after the first, then `xcodegen`.
2. `bash scripts/archive-release.sh`
3. `bash scripts/upload-release.sh` (or `export` to only write `build/export/Murmur.ipa`). It reads `ASC_KEY_ID` and `ASC_ISSUER_ID` from `~/.config/appstoreconnect/env`, with the key at `~/.config/appstoreconnect/AuthKey_<id>.p8`, and runs with the system `rsync`: Homebrew's rsync breaks Xcode's export with "Copy failed".
4. The app record must exist in App Store Connect first (Apps › + › New App, bundle ID `com.theovelikov.murmur`); the API cannot create it.

---

## 3. App Store Connect Metadata (Copy-Paste Ready)

- **Name (30 max):** Murmur: Private Dictation
- **Subtitle (30 max):** Talk, then paste anywhere
- **Primary Category:** Productivity (Secondary: Utilities)
- **Price:** Free. Claude polish uses the user's own Anthropic key, so there is nothing to sell yet.
- **Promotional Text (170 max):**
  > Press the Action Button, talk, and paste. Murmur turns your voice into clean, punctuated text, and the speech recognition runs right on your iPhone.
- **Description:**
  > Murmur turns your voice into clean text you can paste anywhere. Press the Action Button or a Control Center button, talk, press again, and your words are on the clipboard. Speech recognition runs on your iPhone, works offline, and needs no account.
  >
  > • Dictate from any app — Add Dictate to the Action Button or Control Center. Murmur listens in the background while you stay in the app you're using, with a timer and a Stop button in the Dynamic Island.
  > • Private by design — Your voice is recognized on your iPhone and never uploaded. No account, no tracking, no analytics.
  > • Clean text, not a raw transcript — Punctuation, numbers, lists, times, emails and links come out formatted. Murmur knows over 1,600 brands and common developer terms.
  > • Optional polish — Apple Intelligence tidies filler words and punctuation on your iPhone. Add your own Anthropic API key to use Claude instead.
  > • Learns your words — Fix a name once and Murmur spells it right next time. What it learns stays on your iPhone.
  > • Snippets — Say "my address" or "my calendar link" and Murmur types the text you saved.
  > • Transcribe recordings — Import a voice memo or any audio file and get the text in seconds.
  > • Recents — Search, edit, copy and share everything you dictated.
  > • Keyboard and iMessage too — Prefer to dictate straight into a text field? Turn on the Murmur keyboard, or use Murmur from the iMessage app drawer.
- **Keywords (100 max):**
  > speech to text,transcribe,transcription,keyboard,whisper,offline,voice memo,action button,notes
- **Screenshots (6.9-inch, 1320 x 2868):** `docs/screenshots/` — main screen with a dictation, Dynamic Island while listening, Recents, Settings.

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
> 1. Launch Murmur, read the setup screen, and tap **Allow** for the microphone, then **Start Dictating**.
> 2. Tap the green **talk** button and speak. Tap the red **end** button. The text appears on screen and is on the clipboard; paste it into Notes to check.
> 3. **Background dictation:** Settings › Action Button › Controls › Dictate (or Control Center › Add a Control › Dictate). Open Notes, press the control, speak, tap **Stop** in the Dynamic Island, then paste.
> 4. **Keyboard (optional):** Settings › Apps › Murmur › Keyboards › turn on Murmur and Allow Full Access. In any text field, switch to Murmur with the globe key; it starts listening at once and types as you speak.
> 5. Speech recognition runs on the device. The Anthropic API key in Settings is optional and only used for text polish.
>
> **Why `RequestsOpenAccess` (Allow Full Access) is enabled on `MurmurKeyboard`:**
> - iOS requires it for a keyboard extension to use the microphone and to read the user's word list from the shared App Group. If the user adds their own Anthropic API key, the keyboard also uses the network to polish the dictated text. Murmur never logs keystrokes and never transmits audio.
>
> **Why `UIBackgroundModes: audio` is enabled on the main app:**
> - The Dictate control (Action Button, Control Center, Shortcuts) is an `AudioRecordingIntent`: it records in the background so the user stays in the app they are typing in. A Live Activity starts with every recording and shows the elapsed time and a Stop button in the Dynamic Island and on the Lock Screen. When the user stops, the text is placed on the clipboard and the Live Activity shows "Copied" with a word count (never the dictated text) for 4 seconds, then ends.
