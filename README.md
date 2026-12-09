# Murmur: Private Voice to Text for iPhone

Murmur is a private dictation app for iPhone. Press the Action Button or a Control Center button, talk, press again, and clean, punctuated text is on your clipboard, ready to paste into any app. Speech recognition runs entirely on the phone, so it works offline, needs no account, and your voice never leaves the device.

It's free, open source, and coming soon to the App Store.

## What it does

- **Or types as you talk.** Turn on the optional Murmur keyboard to dictate straight into Messages, Mail, Notes, Slack or a terminal. Words appear phrase by phrase, and Murmur only types a word once it's sure of it, so the text doesn't jump around while you speak.
- **Runs on the phone.** A 110M-parameter Parakeet model (via [FluidAudio](https://github.com/FluidInference/FluidAudio)) transcribes locally. Apple's on-device SpeechAnalyzer is available as an alternative engine. No account, no server.
- **Hears a whisper, ignores the room.** Quiet speech gets boosted when the recognizer is confident; background voices, cafe noise and traffic get dropped.
- **Formats what you meant.** Punctuation, numbers, money, times, phone numbers, emails, URLs, lists, "new line", and filler words and stutters removed.
- **Knows your vocabulary.** 1,680 brand names and 175 developer terms with their real casing (`pnpm`, `useEffect`, `PostgreSQL`, `1Password`), plus any words you add in Settings.
- **Optional polish.** A second pass fixes mishearings and punctuation, using Apple Intelligence on the phone, or Claude Haiku if you paste in your own Anthropic API key. The key stays in your Keychain and requests go straight from your phone to Anthropic.
- **Starts from anywhere.** Action Button, Control Center, and a Live Activity.

## Accuracy

From the last full benchmark run (Dec 5, 2026), word error rate on real recorded speech and whispers from the [EARS](https://github.com/facebookresearch/ears_dataset) and [FLEURS](https://huggingface.co/datasets/google/fleurs) datasets, with room noise from [DEMAND](https://zenodo.org/records/1227121) mixed in:

| Condition | Clips | Word error rate |
| --- | --- | --- |
| Normal speech | 60 | 3.2% |
| Whisper | 72 | 9.1% |
| Faint whisper | 72 | 10.8% |
| Whisper in a cafe | 72 | 14.4% |
| Pure background noise (no speech) | 12 | 0 false words |

Median time from first sound to first typed word: 1.3 s.

## Build it

You need a Mac with Xcode 27 (iOS 27 SDK), [XcodeGen](https://github.com/yonaskolb/XcodeGen), and the Hugging Face CLI (`pip install -U huggingface_hub`) to download the speech models.

```bash
git clone https://github.com/theovelikov/murmur.git
cd murmur
scripts/fetch-models.sh   # downloads ~320 MB of Core ML models into Models/
xcodegen                  # regenerates Murmur.xcodeproj from project.yml
open Murmur.xcodeproj
```

To sign it with your own Apple account, change these to your own values:

- `DEVELOPMENT_TEAM` and `bundleIdPrefix` in `project.yml`
- the `PROVISIONING_PROFILE_SPECIFIER` entries in `project.yml` (or set `CODE_SIGN_STYLE: Automatic`)
- the App Group `group.com.theovelikov.murmur` in `project.yml`, the three `.entitlements` files and `Core/Preferences.swift`

Then run `xcodegen` again. The keyboard needs a real iPhone: install the app, open it, allow the microphone, then go to Settings › General › Keyboard › Keyboards, add Murmur and turn on Allow Full Access (iOS only lets a keyboard use the mic with Full Access on).

## How it works

```
mic ──► AudioSource ──► PauseDetector ──► SpeechEngine ──► SpokenText ──► PhraseTyper ──► text field
                         cuts phrases      Parakeet or      formatting      types only        │
                         at pauses         SpeechAnalyzer   + casing        sure words        ▼
                                                                                        Polisher (optional)
```

| Folder | What's in it |
| --- | --- |
| `App/` | The main app: tap-to-talk, recents, settings, onboarding |
| `Keyboard/` | The keyboard extension. iOS keyboards can't hold an `AVAudioEngine` reliably, so `WebAudioSource` captures the mic through a hidden WebKit view |
| `Core/` | Shared engine: speech, phrase cutting, formatting, term casing, polish, preferences |
| `Live/` | Live dictation loop and the voice wave UI used by the keyboard |
| `Widgets/`, `Shared/` | Control Center control, Live Activity, Action Button intent |
| `ModelsKit/` | Framework that bundles the Core ML models once for all extensions |
| `Tests/`, `UITests/` | Unit tests and keyboard UI tests |
| `scripts/eval/` | Benchmarks: phrase formatting, FLEURS, whisper/noise mixes, first-word latency |

## Tests and benchmarks

```bash
xcodebuild test -scheme Murmur -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
scripts/eval/benchmark.sh --fast   # a few minutes
scripts/eval/benchmark.sh --full   # everything, including App Store checks
```

The benchmarks download their datasets on first run and write to `~/scratch/murmur-eval/`. The formatting checks use 2,720 phrases spoken by [Kokoro](https://github.com/thewh1teagle/kokoro-onnx) TTS voices (`scripts/eval/phrases/make.py`); the whisper and noise sets mix EARS and FLEURS speech with DEMAND noise (`scripts/eval/hard/`).

## Privacy

Murmur has no server, no analytics and no tracking. Audio is processed on the phone. The only network call is the optional polish request, and only if you add your own API key. Full policy: [docs/privacy.html](docs/privacy.html).

## Credits

- [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache 2.0) runs the speech models.
- [Parakeet TDT-CTC 110M](https://huggingface.co/FluidInference/parakeet-tdt-ctc-110m-coreml), NVIDIA's model converted to Core ML by FluidInference (CC-BY-4.0).
- Brand casings come from [simple-icons](https://github.com/simple-icons/simple-icons) (CC0) and [cspell-dicts](https://github.com/streetsidesoftware/cspell-dicts) (MIT), via `scripts/sync-proper-nouns.py`.

## License

[MIT](LICENSE)
