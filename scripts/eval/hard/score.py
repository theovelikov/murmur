import json
import re
import sys
from pathlib import Path

meta = json.loads(Path(sys.argv[1]).read_text())
runs = Path(sys.argv[2])


def words(text):
    return re.findall(r"[a-z0-9]+(?:[.,:'][a-z0-9]+)*", text.lower().replace("-", " "))


def distance(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        prev, row[0] = row[0], i
        for j, y in enumerate(b, 1):
            prev, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, prev + (x != y))
    return row[-1]


print(f"{'set':15} {'clips':>5} {'word errors':>11} {'clips perfect':>13} {'empty':>5}")
worst = {}
meta["whisper (same 60)"] = {name: meta["whisper"][name] for name in meta["normal"]}
for variant, clips in meta.items():
    path = runs / variant.split(" ")[0] / "results.json"
    if not path.exists():
        continue
    results = json.loads(path.read_text())
    errors = total = perfect = empty = 0
    for name, text in clips.items():
        got = results.get(name, {}).get("written", "")
        miss = distance(words(text), words(got))
        errors += miss
        total += len(words(text))
        perfect += miss == 0
        empty += not got.strip()
        worst.setdefault(variant, []).append((miss / max(len(words(text)), 1), text, got))
    print(f"{variant:15} {len(clips):5} {100 * errors / total:10.1f}% {perfect:6}/{len(clips):<6} {empty:5}")
for variant, rows in worst.items():
    print(f"\n{variant} worst 3:")
    for rate, want, got in sorted(rows, reverse=True)[:3]:
        print(f"  {100 * rate:4.0f}% want {want[:120]!r}\n        got  {got[:120]!r}")
