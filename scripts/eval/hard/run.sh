#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/../../.." && pwd)"
here="$repo/scripts/eval/hard"
data="$HOME/scratch/murmur-eval/hard-data"
out="${1:-$HOME/scratch/murmur-eval/hard-$(date +%Y%m%d-%H%M%S)}"
fleurs="$HOME/scratch/murmur-eval/fleurs"
mkdir -p "$out" "$data/ears-dl" "$data/demand-dl" "$data/demand"

if [ ! -d "$fleurs/test" ]; then
  echo "run scripts/eval/fleurs/run.sh first" >&2
  exit 1
fi
if [ ! -f "$data/ears/meta.json" ]; then
  for n in 000 001 002 003; do
    curl -sSL --retry 4 -o "$data/ears-dl/test-$n.parquet" "https://huggingface.co/datasets/philgzl/ears/resolve/main/data/test-$n-000000.parquet"
  done
  curl -sSL -o "$data/ears-transcripts.json" https://raw.githubusercontent.com/facebookresearch/ears_dataset/main/transcripts.json
  uv run -q --no-project --with pyarrow python -I "$here/ears.py" "$data/ears-dl" "$data/ears-transcripts.json" "$data/ears"
fi
for scene in PCAFETER PRESTO STRAFFIC TBUS TCAR DKITCHEN; do
  if [ ! -f "$data/demand/$scene.wav" ]; then
    curl -sSL --retry 4 -o "$data/demand-dl/$scene.zip" "https://zenodo.org/api/records/1227121/files/${scene}_16k.zip/content"
    unzip -o -q -j "$data/demand-dl/$scene.zip" "*/ch01.wav" -d "$data/demand-dl/$scene"
    cp "$data/demand-dl/$scene/ch01.wav" "$data/demand/$scene.wav"
  fi
done
if [ ! -f "$data/mixed/meta.json" ]; then
  uv run -q --no-project --with numpy --with soundfile python -I "$here/mix.py" "$data/ears" "$fleurs/test" "$fleurs/test.tsv" "$data/demand" "$data/mixed"
fi

swift build -c release --package-path "$repo/scripts/eval/bench" > "$out/build.log" 2>&1
for set in whisper normal whisper-faint whisper-cafe noise-5db noise-0db; do
  mkdir -p "$out/$set"
  bash "$repo/scripts/eval/bench/parallel.sh" "$data/mixed/$set" "$repo/Models" "$repo/Core/DeveloperTerms.txt" "$out/$set/results.json" > /dev/null
done
python3 "$here/score.py" "$data/mixed/meta.json" "$out" | tee "$out/summary.txt"
