#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/../../.." && pwd)"
out="${1:-$HOME/scratch/murmur-eval/fleurs-$(date +%Y%m%d-%H%M%S)}"
data="$HOME/scratch/murmur-eval/fleurs"
mkdir -p "$out" "$data"

bash "$repo/scripts/fetch-models.sh"
if [ ! -d "$data/test" ]; then
  curl -sSL -o "$data/test.tsv" https://huggingface.co/datasets/google/fleurs/resolve/main/data/en_us/test.tsv
  curl -sSL -o "$data/test.tar.gz" https://huggingface.co/datasets/google/fleurs/resolve/main/data/en_us/audio/test.tar.gz
  tar xzf "$data/test.tar.gz" -C "$data"
fi
swift build -c release --package-path "$repo/scripts/eval/bench" > "$out/build.log" 2>&1
bash "$repo/scripts/eval/bench/parallel.sh" "$data/test" "$repo/Models" "$repo/Core/DeveloperTerms.txt" "$out/results.json"
python3 "$repo/scripts/eval/fleurs/score.py" "$data/test.tsv" "$out/results.json" | tee "$out/summary.txt"
