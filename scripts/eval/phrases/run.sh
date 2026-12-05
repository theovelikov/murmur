#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/../../.." && pwd)"
out="${1:-$HOME/scratch/murmur-eval/phrases-$(date +%Y%m%d-%H%M%S)}"
clips="$HOME/scratch/murmur-eval/phrase-clips"
mkdir -p "$out"

bash "$repo/scripts/fetch-models.sh"
if [ ! -f "$clips/meta.json" ] || [ "$repo/scripts/eval/phrases/phrases.tsv" -nt "$clips/meta.json" ] || [ "$repo/scripts/eval/phrases/make.py" -nt "$clips/meta.json" ]; then
  python3 "$repo/scripts/eval/phrases/make.py" "$clips"
fi
swift build -c release --package-path "$repo/scripts/eval/bench" > "$out/build.log" 2>&1
"$repo/scripts/eval/bench/.build/release/bench" "$clips" "$repo/Models" "$repo/Core/DeveloperTerms.txt" "$out/results.json"
python3 "$repo/scripts/eval/phrases/score.py" "$clips" "$out/results.json" | tee "$out/summary.txt"
GUESS_COST_MS=250 "$repo/scripts/eval/bench/.build/release/bench" "$clips" "$repo/Models" "$repo/Core/DeveloperTerms.txt" "$out/unused.json" first-word | tee -a "$out/summary.txt"
