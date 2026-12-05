#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/../.." && pwd)"
sim="${SIM:-0A032388-FBAB-4440-895F-C94A80676E26}"
out="${1:-$HOME/scratch/murmur-eval/$(date +%Y%m%d-%H%M%S)}"
build="$HOME/scratch/murmur-eval/build"
mkdir -p "$out"

cd "$repo"
xcodegen generate --quiet
xcrun simctl boot "$sim" 2>/dev/null || true
xcodebuild build-for-testing -scheme MurmurEval -configuration Release \
  -destination "id=$sim" -derivedDataPath "$build" -quiet > "$out/build.log" 2>&1

app="$build/Build/Products/Release-iphonesimulator/Murmur.app"
xcrun simctl install "$sim" "$app"
docs="$(xcrun simctl get_app_container "$sim" com.theovelikov.murmur data)/Documents"
mkdir -p "$docs"
cp scripts/eval/clip.wav "$docs/clip.wav"
log="$docs/murmur.log"
: > "$log" 2>/dev/null || true

TEST_RUNNER_EVAL_OUT="$out" xcodebuild test-without-building -scheme MurmurEval -configuration Release \
  -destination "id=$sim" -derivedDataPath "$build" \
  -only-testing:MurmurUITests/EvalTests${ONLY:+/$ONLY} > "$out/test.log" 2>&1 || echo "eval tests failed, see $out/test.log"

docs="$(xcrun simctl get_app_container "$sim" com.theovelikov.murmur data)/Documents"
cp "$docs/murmur.log" "$out/murmur.log"

python3 "$repo/scripts/eval/score.py" "$out"
