#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd)"
bench_dir="$repo/scripts/eval/bench"
bench="$bench_dir/.build/release/bench"
scratch="$HOME/scratch/murmur-eval"
out="$scratch/preemptive-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"

echo "==> 1/4 Building bench & running MurmurTests"
swift build -c release --package-path "$bench_dir" > "$out/bench-build.log" 2>&1
xcodebuild test -project "$repo/Murmur.xcodeproj" -scheme Murmur \
  -destination 'platform=iOS Simulator,id=0A032388-FBAB-4440-895F-C94A80676E26' \
  -only-testing:MurmurTests -derivedDataPath "$scratch/unit-build" CODE_SIGNING_ALLOWED=NO \
  2>&1 | grep -E "Test run with|TEST SUCCEEDED|TEST FAILED|Failing tests"

echo "==> 2/4 Phrase & FLEURS formatter regression check"
if [ -f "$scratch/phrases-18/results.json" ]; then
  "$bench" reformat "$scratch/phrases-18/results.json" "$out/phrases.json" > /dev/null
  python3 "$repo/scripts/eval/phrases/score.py" "$scratch/phrase-clips" "$out/phrases.json" | grep -E "^all |clips typed exactly right"
fi
if [ -f "$scratch/fleurs-18/results.json" ]; then
  "$bench" reformat "$scratch/fleurs-18/results.json" "$out/fleurs.json" > /dev/null
  python3 "$repo/scripts/eval/fleurs/score.py" "$scratch/fleurs/test.tsv" "$out/fleurs.json" | head -n 4
fi

echo "==> 3/4 Pure background noise check (must be 0 false words)"
if [ -d "$scratch/hard-data/demand" ]; then
  mkdir -p "$out/noise-clips"
  python3 - "$scratch/hard-data/demand" "$out/noise-clips" <<'PY'
import glob, os, sys, wave
src, dst = sys.argv[1], sys.argv[2]
for p in sorted(glob.glob(os.path.join(src, "*.wav"))):
    w = wave.open(p, "rb")
    w.setpos(16000 * 30)
    raw = w.readframes(16000 * 6)
    o = wave.open(os.path.join(dst, os.path.basename(p)), "wb")
    o.setnchannels(1); o.setsampwidth(2); o.setframerate(16000)
    o.writeframes(raw); o.close()
PY
  "$bench" "$out/noise-clips" "$repo/Models" "$repo/Core/DeveloperTerms.txt" "$out/noise.json" > /dev/null
  python3 - "$out/noise.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
bad = {k: v["written"] for k, v in data.items() if v["written"].strip()}
print(f"Pure noise clips empty: {len(data) - len(bad)}/{len(data)}")
if bad:
    print("FAIL - background noise produced words:", bad)
    sys.exit(1)
PY
fi

echo "==> 4/4 Real iPhone recordings regression check (including whispers)"
if [ -d "$scratch/real-phone" ] && ls "$scratch/real-phone/"*.wav >/dev/null 2>&1; then
  "$bench" "$scratch/real-phone" "$repo/Models" "$repo/Core/DeveloperTerms.txt" "$out/real-phone.json" > /dev/null
  python3 - "$out/real-phone.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
checks = {
    "20261205T234218Z.wav": ["feel nicer"],
    "20261205T234243Z.wav": ["local model"],
    "20261206T000020Z.wav": ["whispering works", "hear this"],
    "20261206T001811Z.wav": ["interesting"],
}
failed = False
for k, v in sorted(data.items()):
    print(f"  {k}: {v['written']!r}")
    for needle in checks.get(k, []):
        if needle.lower() not in v["written"].lower():
            print(f"  FAIL: {k} missing expected substring {needle!r}")
            failed = True
if failed:
    sys.exit(1)
PY
fi

echo "==> ALL PREEMPTIVE CHECKS PASSED"
