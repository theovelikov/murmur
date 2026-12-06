#!/bin/bash
set -euo pipefail

MODE="fast"
SKIP_BUILD=0
for arg in "$@"; do
  case "$arg" in
    --fast) MODE="fast" ;;
    --full) MODE="full" ;;
    --skip-release-build) SKIP_BUILD=1 ;;
    *) echo "Usage: $0 [--fast|--full] [--skip-release-build]" >&2; exit 2 ;;
  esac
done

repo="$(cd "$(dirname "$0")/../.." && pwd)"
bench_dir="$repo/scripts/eval/bench"
bench="$bench_dir/.build/release/bench"
scratch="$HOME/scratch/murmur-eval"
out="$scratch/bench-$MODE-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$out"

started_at=$(date +%s)
echo "============================================================"
echo "Murmur Comprehensive Benchmark ($MODE mode)"
echo "Output: $out"
echo "============================================================"

echo ""
echo "==> 1/7 Building bench & running MurmurTests (unit + polisher + lifecycle)"
swift build -c release --package-path "$bench_dir" > "$out/bench-build.log" 2>&1
xcodebuild test -project "$repo/Murmur.xcodeproj" -scheme Murmur \
  -destination 'platform=iOS Simulator,id=0A032388-FBAB-4440-895F-C94A80676E26' \
  -only-testing:MurmurTests -derivedDataPath "$scratch/unit-build" CODE_SIGNING_ALLOWED=NO \
  2>&1 | tee "$out/unit-tests.log" | grep -E "Test run with|TEST SUCCEEDED|TEST FAILED|Failing tests|✘"

echo ""
echo "==> 2/7 Running WebAudioSource JavaScript state-machine tests"
node "$repo/scripts/eval/test-web-audio.mjs"

echo ""
echo "==> 3/7 Phrase (2,720 clips) & FLEURS (647 clips) formatter regression check"
phrases_exact=""
fleurs_wer=""
if [ -f "$scratch/phrases-18/results.json" ]; then
  "$bench" reformat "$scratch/phrases-18/results.json" "$out/phrases.json" > /dev/null
  phrases_out=$(python3 "$repo/scripts/eval/phrases/score.py" "$scratch/phrase-clips" "$out/phrases.json")
  echo "$phrases_out" | grep -E "^all |clips typed exactly right"
  phrases_exact=$(echo "$phrases_out" | sed -n 's/.*: \([0-9]*\) of .*/\1/p' | head -n 1)
fi
if [ -f "$scratch/fleurs-18/results.json" ]; then
  "$bench" reformat "$scratch/fleurs-18/results.json" "$out/fleurs.json" > /dev/null
  fleurs_out=$(python3 "$repo/scripts/eval/fleurs/score.py" "$scratch/fleurs/test.tsv" "$out/fleurs.json")
  echo "$fleurs_out" | head -n 4
  fleurs_wer=$(echo "$fleurs_out" | sed -n 's/^word errors: *\([0-9.]*\)%.*/\1/p' | head -n 1)
fi

echo ""
echo "==> 4/7 Pure background noise rejection (12 DEMAND scenes: 6s + 12s, must be 0 words)"
if [ -d "$scratch/hard-data/demand" ]; then
  mkdir -p "$out/noise-clips"
  python3 - "$scratch/hard-data/demand" "$out/noise-clips" <<'PY'
import glob, os, sys, wave
src, dst = sys.argv[1], sys.argv[2]
for p in sorted(glob.glob(os.path.join(src, "*.wav"))):
    base = os.path.splitext(os.path.basename(p))[0]
    for label, start_s, dur_s in [("6s", 30, 6), ("12s", 60, 12)]:
        w = wave.open(p, "rb")
        w.setpos(16000 * start_s)
        raw = w.readframes(16000 * dur_s)
        o = wave.open(os.path.join(dst, f"{base}_{label}.wav"), "wb")
        o.setnchannels(1); o.setsampwidth(2); o.setframerate(16000)
        o.writeframes(raw); o.close()
PY
  bash "$repo/scripts/eval/bench/parallel.sh" "$out/noise-clips" "$repo/Models" "$repo/Core/DeveloperTerms.txt" "$out/noise.json" > /dev/null
fi

echo ""
echo "==> 5/7 Real iPhone recordings regression check (normal + whispers + long dictation)"
if [ -d "$scratch/real-phone" ] && ls "$scratch/real-phone/"*.wav >/dev/null 2>&1; then
  "$bench" "$scratch/real-phone" "$repo/Models" "$repo/Core/DeveloperTerms.txt" "$out/real-phone.json" > /dev/null
fi

echo ""
echo "==> 6/7 Hard audio benchmark (normal, whisper, whisper-faint, whisper-cafe, noise-5db, noise-0db)"
if [ -d "$scratch/hard-data/mixed" ]; then
  mkdir -p "$out/hard"
  for set in normal whisper whisper-faint whisper-cafe noise-5db noise-0db; do
    mkdir -p "$out/hard/$set"
    if [ "$MODE" = "fast" ]; then
      # Deterministic 20-clip stratified subset per condition (120 clips total)
      sample_dir="$out/hard-sample/$set"
      mkdir -p "$sample_dir"
      python3 - "$scratch/hard-data/mixed/$set" "$sample_dir" <<'PY'
import os, sys
src, dst = sys.argv[1], sys.argv[2]
files = sorted(f for f in os.listdir(src) if f.endswith(".wav"))
step = max(1, len(files) // 20)
picked = files[::step][:20]
for f in picked:
    os.symlink(os.path.join(src, f), os.path.join(dst, f))
PY
      bash "$repo/scripts/eval/bench/parallel.sh" "$sample_dir" "$repo/Models" "$repo/Core/DeveloperTerms.txt" "$out/hard/$set/results.json" > /dev/null
    else
      bash "$repo/scripts/eval/bench/parallel.sh" "$scratch/hard-data/mixed/$set" "$repo/Models" "$repo/Core/DeveloperTerms.txt" "$out/hard/$set/results.json" > /dev/null
    fi
  done
fi

first_word_median=""
first_word_p90=""
if [ "$MODE" = "full" ] && [ -d "$scratch/hard-data/mixed/normal" ]; then
  echo ""
  echo "==> 6b/7 First-word streaming latency check (keyboard pace)"
  lat_out=$(GUESS_COST_MS=180 "$bench" "$scratch/hard-data/mixed/normal" "$repo/Models" "$repo/Core/DeveloperTerms.txt" "$out/latency.json" first-word)
  echo "  $lat_out"
  first_word_median=$(echo "$lat_out" | sed -n 's/.*median \([0-9]*\) ms.*/\1/p')
  first_word_p90=$(echo "$lat_out" | sed -n 's/.*slowest tenth \([0-9]*\) ms.*/\1/p')
fi

python3 - "$out/extra-metrics.json" "$phrases_exact" "$fleurs_wer" "$first_word_median" "$first_word_p90" <<'PY'
import json, sys
out, pe, fw, med, p90 = sys.argv[1:]
d = {}
if pe: d["phrases_exact"] = int(pe)
if fw: d["fleurs_wer"] = float(fw)
if med: d["first_word_median_ms"] = int(med)
if p90: d["first_word_p90_ms"] = int(p90)
open(out, "w").write(json.dumps(d, indent=2))
PY

echo ""
echo "==> 7/7 Scoring gates & App Store readiness audit"
python3 "$repo/scripts/eval/score_benchmark.py" "$MODE" "$out" "$repo" "$scratch"

if [ "$MODE" = "full" ] && [ "$SKIP_BUILD" -eq 0 ]; then
  echo ""
  echo "==> Bonus: Verifying clean Simulator Release build of all app + extension targets"
  xcodebuild build -project "$repo/Murmur.xcodeproj" -scheme Murmur -configuration Release \
    -destination 'platform=iOS Simulator,id=0A032388-FBAB-4440-895F-C94A80676E26' \
    -derivedDataPath "$scratch/release-sim-build" CODE_SIGNING_ALLOWED=NO \
    > "$out/release-build.log" 2>&1
  echo "  Release simulator build (App + Keyboard + Messages + Widgets): PASS"
fi

elapsed=$(( $(date +%s) - started_at ))
echo "Completed in ${elapsed}s."
