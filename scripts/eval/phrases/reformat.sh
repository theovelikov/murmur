#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/../../.." && pwd)"
earlier="$1"
out="${2:-$HOME/scratch/murmur-eval/reformat-$(date +%Y%m%d-%H%M%S)}"
clips="$HOME/scratch/murmur-eval/phrase-clips"
mkdir -p "$out"

swift build -c release --package-path "$repo/scripts/eval/bench" > "$out/build.log" 2>&1
"$repo/scripts/eval/bench/.build/release/bench" reformat "$earlier/results.json" "$out/results.json"
python3 "$repo/scripts/eval/phrases/score.py" "$clips" "$out/results.json" | tee "$out/summary.txt"
