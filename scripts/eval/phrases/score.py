import json
import os
import re
import sys
import urllib.request
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

clips = Path(sys.argv[1])
results = json.loads(Path(sys.argv[2]).read_text())
meta = json.loads((clips / "meta.json").read_text())
repo = Path(__file__).resolve().parents[3]


def same(a, b):
    def norm(text):
        return re.sub(r"[ \t]+", " ", text.strip()).rstrip(".!")
    return norm(a) == norm(b)


def words(text):
    return re.findall(r"[a-z0-9$%:.']+", text.lower().replace(",", " ").replace("-", " "))


def distance(a, b):
    row = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        prev, row[0] = row[0], i
        for j, y in enumerate(b, 1):
            prev, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, prev + (x != y))
    return row[-1]


variants = ["clean", "quiet", "noisy", "quick"]
passed = defaultdict(lambda: [0, 0])
errors = defaultdict(lambda: [0, 0])
failures = []
for name, info in sorted(meta.items()):
    got = results[name]["written"]
    ok = any(same(got, want) for want in info["expected"])
    for key in [(info["category"], info["variant"]), ("all", info["variant"]), (info["category"], "all"), ("all", "all")]:
        passed[key][0] += ok
        passed[key][1] += 1
    want = words(info["expected"][0].rstrip("."))
    errors[info["variant"]][0] += distance(want, words(got.rstrip(".")))
    errors[info["variant"]][1] += len(want)
    if not ok:
        failures.append((name, info, results[name]))

categories = sorted({info["category"] for info in meta.values()}, key=lambda c: list(dict.fromkeys(i["category"] for i in meta.values())).index(c))
print(f"{'':10}" + "".join(f"{v:>8}" for v in variants + ["all"]))
for category in categories + ["all"]:
    cells = []
    for variant in variants + ["all"]:
        ok, total = passed[(category, variant)]
        cells.append(f"{100 * ok / total:7.0f}%" if total else "       -")
    print(f"{category:10}" + "".join(cells))
print("word error " + "".join(f"{100 * e / max(t, 1):7.1f}%" for e, t in (errors[v] for v in variants)))
ok, total = passed[("all", "all")]
print(f"\n{ok}/{total} clips typed exactly right")

seen = set()
print("\nFailures (first per phrase and variant):")
for name, info, result in failures:
    key = (info["spoken"], info["variant"])
    if key in seen:
        continue
    seen.add(key)
    print(f"  [{info['variant']}] want {info['expected'][0]!r}\n{'':12}got  {result['written']!r}")

key = os.environ.get("ANTHROPIC_API_KEY")
if key and failures:
    swift = (repo / "Core/Cleanup.swift").read_text()
    system = re.sub(r"\\\n\s*", "", re.search(r'static let instructions = """\n(.*?)\n\s*"""', swift, re.S).group(1))
    system = "\n".join(line.strip() for line in system.splitlines())

    def clean(heard):
        body = json.dumps({"model": "claude-opus-5-5", "max_tokens": 1024, "system": system,
                           "messages": [{"role": "user", "content": f"<transcript>\n{heard}\n</transcript>"}],
                           "output_config": {"effort": "low"}}).encode()
        request = urllib.request.Request("https://api.anthropic.com/v1/messages", body, {
            "content-type": "application/json", "x-api-key": key, "anthropic-version": "2026-10-21"})
        with urllib.request.urlopen(request, timeout=60) as response:
            return "".join(b.get("text", "") for b in json.load(response)["content"]).strip()

    heard = sorted({result["heard"] for _, _, result in failures})
    with ThreadPoolExecutor(8) as pool:
        cleaned = dict(zip(heard, pool.map(clean, heard)))
    fixed = [(info, result, cleaned[result["heard"]]) for _, info, result in failures
             if any(same(cleaned[result["heard"]], want) for want in info["expected"])]
    print(f"\nClaude check: Claude's cleanup gets {len(fixed)} of {len(failures)} failures right. Where it beats us:")
    shown = set()
    for info, result, text in fixed:
        if info["spoken"] in shown:
            continue
        shown.add(info["spoken"])
        print(f"  want {info['expected'][0]!r}\n    us     {result['written']!r}\n    claude {text!r}")
