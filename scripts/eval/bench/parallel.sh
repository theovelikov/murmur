#!/bin/bash
set -euo pipefail

bench="$(cd "$(dirname "$0")" && pwd)/.build/release/bench"
clips="$1"
models="$2"
terms="$3"
output="$4"
workers="${WORKERS:-6}"
parts="$(mktemp -d)"

pids=()
for shard in $(seq 0 $((workers - 1))); do
  SHARD="$shard/$workers" "$bench" "$clips" "$models" "$terms" "$parts/$shard.json" > /dev/null &
  pids+=($!)
done
for pid in "${pids[@]}"; do wait "$pid"; done
python3 - "$output" "$parts"/*.json <<'EOF'
import json
import sys

merged = {}
for part in sys.argv[2:]:
    merged.update(json.load(open(part)))
json.dump(merged, open(sys.argv[1], "w"), indent=2, sort_keys=True)
print(f"transcribed {len(merged)} clips")
EOF
