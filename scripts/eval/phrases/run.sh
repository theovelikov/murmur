#!/bin/bash
set -euo pipefail

repo="$(cd "$(dirname "$0")/../../.." && pwd)"
out="${1:-$HOME/scratch/murmur-eval/phrases-$(date +%Y%m%d-%H%M%S)}"
clips="$HOME/scratch/murmur-eval/phrase-clips"
mkdir -p "$out"

bash "$repo/scripts/fetch-models.sh"
kokoro="$HOME/scratch/murmur-eval/kokoro"
if [ ! -x "$kokoro/.venv/bin/python" ]; then
  uv venv -q --python 3.12 "$kokoro/.venv"
  uv pip install -q --python "$kokoro/.venv/bin/python" kokoro-onnx soundfile scipy
fi
for file in kokoro-v1.0.onnx voices-v1.0.bin; do
  [ -f "$kokoro/$file" ] || curl -sSL -o "$kokoro/$file" "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/$file"
done
if [ ! -f "$clips/meta.json" ] || [ "$repo/scripts/eval/phrases/phrases.tsv" -nt "$clips/meta.json" ] || [ "$repo/scripts/eval/phrases/make.py" -nt "$clips/meta.json" ]; then
  "$kokoro/.venv/bin/python" "$repo/scripts/eval/phrases/make.py" "$clips" "$kokoro"
fi
swift build -c release --package-path "$repo/scripts/eval/bench" > "$out/build.log" 2>&1
bash "$repo/scripts/eval/bench/parallel.sh" "$clips" "$repo/Models" "$repo/Core/DeveloperTerms.txt" "$out/results.json"
python3 "$repo/scripts/eval/phrases/score.py" "$clips" "$out/results.json" | tee "$out/summary.txt"
GUESS_COST_MS=250 "$repo/scripts/eval/bench/.build/release/bench" "$clips" "$repo/Models" "$repo/Core/DeveloperTerms.txt" "$out/unused.json" first-word | tee -a "$out/summary.txt"
