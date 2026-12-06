#!/usr/bin/env python3
"""Score and enforce regression gates for the unified Murmur benchmark."""
import json
import os
import re
import sys
from pathlib import Path


def words(text: str) -> list[str]:
    return re.findall(r"[a-z0-9]+(?:[.,:'][a-z0-9]+)*", text.lower().replace("-", " "))


def edit_distance(a: list[str], b: list[str]) -> int:
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        prev, row[0] = row[0], i
        for j, y in enumerate(b, 1):
            prev, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, prev + (x != y))
    return row[-1]


def score_hard(meta_path: Path, hard_dir: Path, fast_mode: bool):
    meta = json.loads(meta_path.read_text())
    # Ceilings are slightly wider for the 20-clip fast sample due to sample variance
    ceilings = {
        "normal": (5.5 if fast_mode else 4.5, 0),
        "whisper": (13.0 if fast_mode else 11.0, 0),
        "whisper-faint": (16.0 if fast_mode else 13.0, 1),
        "whisper-cafe": (21.0 if fast_mode else 17.5, 1),
        "noise-5db": (26.0 if fast_mode else 23.0, 2),
        "noise-0db": (34.0 if fast_mode else 29.5, 6),
    }
    summary = {}
    failures = []
    print(f"\n{'hard set':15} {'clips':>5} {'WER':>8} {'perfect':>10} {'empty':>6} {'gate':>10}")
    print("-" * 60)
    for variant in ["normal", "whisper", "whisper-faint", "whisper-cafe", "noise-5db", "noise-0db"]:
        res_path = hard_dir / variant / "results.json"
        if not res_path.exists():
            continue
        results = json.loads(res_path.read_text())
        clips = meta[variant]
        errors = total = perfect = empty = counted = 0
        for name, got_obj in results.items():
            if name not in clips:
                continue
            counted += 1
            want = clips[name]
            got = got_obj.get("written", "")
            miss = edit_distance(words(want), words(got))
            errors += miss
            total += len(words(want))
            perfect += int(miss == 0)
            empty += int(not got.strip())
        wer = 100.0 * errors / max(total, 1)
        max_wer, max_empty = ceilings[variant]
        ok = wer <= max_wer and empty <= max_empty
        status = "PASS" if ok else "FAIL"
        print(f"{variant:15} {counted:5d} {wer:7.1f}% {perfect:4d}/{counted:<5d} {empty:6d} {status:>10}")
        summary[variant] = {
            "clips": counted,
            "wer": round(wer, 2),
            "perfect": perfect,
            "empty": empty,
            "max_wer": max_wer,
            "max_empty": max_empty,
            "pass": ok,
        }
        if not ok:
            failures.append(
                f"hard/{variant}: WER {wer:.1f}% (max {max_wer}%), empty {empty} (max {max_empty})"
            )
    return summary, failures


def score_noise(noise_path: Path):
    data = json.loads(noise_path.read_text())
    bad = {k: v["written"] for k, v in data.items() if v["written"].strip()}
    clean = len(data) - len(bad)
    ok = len(bad) == 0 and len(data) > 0
    print(f"\nPure background noise empty: {clean}/{len(data)} [{'PASS' if ok else 'FAIL'}]")
    if bad:
        for k, v in sorted(bad.items()):
            print(f"  FALSE WORDS in {k}: {v!r}")
    return {"clean": clean, "total": len(data), "false_words": bad, "pass": ok}, (
        [] if ok else [f"pure-noise produced false words in {list(bad.keys())}"]
    )


def score_real_phone(real_path: Path):
    data = json.loads(real_path.read_text())
    checks = {
        "20261205T234152Z.wav": {"substrings": ["testing it out", "transcription logs"], "min_words": 25},
        "20261205T234218Z.wav": {"substrings": ["feel nicer", "enjoying this"], "min_words": 25},
        "20261205T234243Z.wav": {"substrings": ["local model", "cleanup"], "min_words": 30},
        "20261206T000020Z.wav": {"substrings": ["whispering works", "hear this"], "min_words": 20},
        "20261206T001811Z.wav": {"substrings": ["hear me now", "interesting"], "min_words": 12},
        "20261206T003019Z.wav": {"substrings": ["proud of you", "production ready", "dictation first"], "min_words": 40},
    }
    failures = []
    summary = {}
    print("\nReal iPhone recordings:")
    for name, entry in sorted(data.items()):
        written = entry.get("written", "")
        wc = len(words(written))
        spec = checks.get(name, {})
        clip_ok = True
        for needle in spec.get("substrings", []):
            if needle.lower() not in written.lower():
                failures.append(f"real-phone/{name}: missing expected substring {needle!r}")
                clip_ok = False
        min_w = spec.get("min_words", 0)
        if wc < min_w:
            failures.append(f"real-phone/{name}: only {wc} words (expected >= {min_w})")
            clip_ok = False
        tag = "PASS" if clip_ok else "FAIL"
        preview = written if len(written) <= 105 else written[:102] + "..."
        print(f"  [{tag}] {name} ({wc:2d}w, {entry.get('ms', 0):4d}ms): {preview!r}")
        summary[name] = {"words": wc, "ms": entry.get("ms", 0), "written": written, "pass": clip_ok}
    return summary, failures


def audit_app_store(repo: Path):
    checks = []

    def check(name: str, ok: bool, detail: str, blocking: bool = True):
        checks.append({"name": name, "ok": ok, "detail": detail, "blocking": blocking})

    app_plist = (repo / "App/Info.plist").read_text()
    kb_plist = (repo / "Keyboard/Info.plist").read_text()
    msg_plist = (repo / "Messages/Info.plist").read_text()
    web_audio = (repo / "Keyboard/WebAudioSource.swift").read_text()
    diagnostics = (repo / "Core/Diagnostics.swift").read_text()
    settings = (repo / "App/SettingsView.swift").read_text()

    check("App NSMicrophoneUsageDescription", "NSMicrophoneUsageDescription" in app_plist, "App/Info.plist")
    check("App NSSpeechRecognitionUsageDescription", "NSSpeechRecognitionUsageDescription" in app_plist, "App/Info.plist")
    check("App ITSAppUsesNonExemptEncryption", "ITSAppUsesNonExemptEncryption" in app_plist, "App/Info.plist")
    check("App UIRequiresFullScreen", "UIRequiresFullScreen" in app_plist, "App/Info.plist")
    check("Keyboard NSMicrophoneUsageDescription", "NSMicrophoneUsageDescription" in kb_plist, "Keyboard/Info.plist")
    check("Keyboard NSSpeechRecognitionUsageDescription", "NSSpeechRecognitionUsageDescription" in kb_plist, "Keyboard/Info.plist")
    check("Messages NSMicrophoneUsageDescription", "NSMicrophoneUsageDescription" in msg_plist, "Messages/Info.plist")
    check("Messages NSSpeechRecognitionUsageDescription", "NSSpeechRecognitionUsageDescription" in msg_plist, "Messages/Info.plist")

    privacy_manifest = repo / "Core/PrivacyInfo.xcprivacy"
    brand_casing = repo / "Core/BrandCasing.txt"
    pbxproj = (repo / "Murmur.xcodeproj/project.pbxproj").read_text()
    check("PrivacyInfo.xcprivacy present", privacy_manifest.exists(), "Core/PrivacyInfo.xcprivacy")
    check("PrivacyInfo.xcprivacy bundled in all 4 app/extension targets", pbxproj.count("PrivacyInfo.xcprivacy in Resources") >= 4, "Murmur.xcodeproj/project.pbxproj")
    check("BrandCasing.txt present & bundled", brand_casing.exists() and pbxproj.count("BrandCasing.txt in Resources") >= 3, "Core/BrandCasing.txt")
    if privacy_manifest.exists():
        manifest_text = privacy_manifest.read_text()
        check("Privacy manifest declares UserDefaults CA92.1", "CA92.1" in manifest_text, "Core/PrivacyInfo.xcprivacy")

    check(
        "Raw WAV recording opt-in only (off by default)",
        "Preferences.saveDiagnosticAudio" in web_audio,
        "Keyboard/WebAudioSource.swift",
    )
    check(
        "Diagnostics log has size cap/rotation",
        "maxBytes" in diagnostics,
        "Core/Diagnostics.swift",
    )
    check(
        "Settings explains Full Access & privacy policy",
        "PrivacyPolicyView" in settings and "OnboardingView" in settings,
        "App/SettingsView.swift",
    )

    print("\nApp Store readiness static audit:")
    failures = []
    for item in checks:
        tag = "PASS" if item["ok"] else ("FAIL" if item["blocking"] else "WARN")
        print(f"  [{tag}] {item['name']} ({item['detail']})")
        if not item["ok"] and item["blocking"]:
            failures.append(f"app-store/{item['name']}")
    return checks, failures


def main():
    mode = sys.argv[1]
    out_dir = Path(sys.argv[2])
    repo = Path(sys.argv[3])
    scratch = Path(sys.argv[4])
    fast_mode = mode == "fast"

    report = {"mode": mode, "gates": {}, "failures": []}
    failures = []

    noise_path = out_dir / "noise.json"
    if noise_path.exists():
        res, fail = score_noise(noise_path)
        report["gates"]["pure_noise"] = res
        failures.extend(fail)

    real_path = out_dir / "real-phone.json"
    if real_path.exists():
        res, fail = score_real_phone(real_path)
        report["gates"]["real_phone"] = res
        failures.extend(fail)

    hard_meta = scratch / "hard-data/mixed/meta.json"
    hard_dir = out_dir / "hard"
    if hard_meta.exists() and hard_dir.exists():
        res, fail = score_hard(hard_meta, hard_dir, fast_mode=fast_mode)
        report["gates"]["hard"] = res
        failures.extend(fail)

    audit_res, audit_fail = audit_app_store(repo)
    report["gates"]["app_store_audit"] = audit_res
    failures.extend(audit_fail)

    metrics_file = out_dir / "extra-metrics.json"
    if metrics_file.exists():
        extra = json.loads(metrics_file.read_text())
        report["gates"]["extra"] = extra
        if "phrases_exact" in extra and extra["phrases_exact"] < 2290:
            failures.append(f"phrases exact {extra['phrases_exact']} < 2290")
        if "fleurs_wer" in extra and extra["fleurs_wer"] > 12.5:
            failures.append(f"fleurs WER {extra['fleurs_wer']}% > 12.5%")
        if "first_word_median_ms" in extra and extra["first_word_median_ms"] > 1400:
            failures.append(f"first-word median {extra['first_word_median_ms']}ms > 1400ms")
        if "first_word_p90_ms" in extra and extra["first_word_p90_ms"] > 2400:
            failures.append(f"first-word p90 {extra['first_word_p90_ms']}ms > 2400ms")

    report["failures"] = failures
    (out_dir / "summary.json").write_text(json.dumps(report, indent=2) + "\n")

    baseline_path = scratch / f"baseline-{mode}.json"
    if baseline_path.exists() and "hard" in report["gates"]:
        prev = json.loads(baseline_path.read_text()).get("gates", {}).get("hard", {})
        diffs = []
        for variant, cur in report["gates"]["hard"].items():
            if variant in prev:
                delta = cur["wer"] - prev[variant]["wer"]
                if abs(delta) >= 0.1:
                    diffs.append(f"{variant}: {delta:+.1f}% WER")
        if diffs:
            print("\nDelta vs previous baseline:", ", ".join(diffs))

    if failures:
        print("\nBENCHMARK FAILED:")
        for f in failures:
            print(f"  - {f}")
        sys.exit(1)

    baseline_path.write_text(json.dumps(report, indent=2) + "\n")
    print(f"\nALL BENCHMARK GATES PASSED ({mode} mode). Saved {out_dir / 'summary.json'}")


if __name__ == "__main__":
    main()
