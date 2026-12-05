import json
import re
import sys
from pathlib import Path

out = Path(sys.argv[1])
reference = (Path(__file__).parent / "clip.txt").read_text()


def words(text):
    return re.sub(r"[^a-z0-9 ]", " ", text.lower().replace("-", " ")).split()


def wer(ref, hyp):
    r, h = words(ref), words(hyp)
    row = list(range(len(h) + 1))
    for i, rw in enumerate(r, 1):
        prev, row[0] = row[0], i
        for j, hw in enumerate(h, 1):
            prev, row[j] = row[j], min(row[j] + 1, row[j - 1] + 1, prev + (rw != hw))
    return round(row[-1] / len(r), 4)


def app_result():
    log = out / "murmur.log"
    if not log.exists():
        return None
    lines = log.read_text().splitlines()
    evals = [i for i, l in enumerate(lines) if " EVAL " in l]
    if not evals:
        return None
    result = json.loads(lines[evals[-1]].split(" EVAL ", 1)[1])
    listening = [l for l in lines[: evals[-1]] if " listening " in l and "ms after start" in l]
    if listening:
        result["listening_ms"] = int(re.search(r"listening (\d+) ms", listening[-1]).group(1))
    result["wer"] = wer(reference, result["text"])
    return result


def keyboard_result():
    path = out / "keyboard.json"
    if not path.exists():
        return None
    result = json.loads(path.read_text())
    result["wer"] = wer(reference, result["text"])
    return result


results = {"app": app_result(), "keyboard": keyboard_result()}
(out / "results.json").write_text(json.dumps(results, indent=2, sort_keys=True))

rows = []
app = results["app"]
if app:
    rows += [
        f"App first frame after the scene connects: {app['first_frame_ms']} ms ({app['launch_to_frame_ms']} ms from app init)",
        f"App listening after start: {app.get('listening_ms', '?')} ms",
        f"App copy after the speech ends: {app['copy_ms']} ms",
        f"App word error rate: {app['wer']:.1%}",
        f"App frames over 34 ms: {app['stalls_over_34ms']} of {app['frames']} (worst {app['worst_stall_ms']} ms)",
        "App stalls (seconds after init: ms): " + ", ".join(f"{s['at_ms'] / 1000:.1f}: {s['ms']}" for s in app.get("stalls", [])),
        f"App CPU: {app['cpu_s']:.1f} s for {app['wall_s']:.1f} s wall",
    ]
else:
    rows.append("App: no EVAL line in murmur.log")
keyboard = results["keyboard"]
if keyboard:
    rows += [
        f"Keyboard first word after switching to it: {keyboard['first_word_s']:.2f} s",
        f"Keyboard rewrites of typed text: {keyboard['rewrites']}",
        f"Keyboard final text settled after the speech ended: {keyboard['final_after_stop_s']:.2f} s",
        f"Keyboard word error rate: {keyboard['wer']:.1%}",
    ]
else:
    rows.append("Keyboard: no keyboard.json")
shots = sorted(p.name for p in out.glob("*.png"))
rows.append(f"Screenshots: {', '.join(shots) or 'none'}")
summary = "\n".join(rows)
(out / "summary.md").write_text(summary + "\n")
print(f"{out}\n{summary}")
