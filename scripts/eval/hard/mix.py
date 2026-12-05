import csv
import json
import random
import sys
from pathlib import Path

import numpy as np
import soundfile

ears, fleurs, tsv, noises, out = (Path(arg) for arg in sys.argv[1:6])
rate = 16000
pick = random.Random(7)
scenes = {path.stem: soundfile.read(path, dtype="float32")[0] for path in sorted(noises.glob("*.wav"))}


def active_rms(audio):
    frames = audio[: len(audio) // 320 * 320].reshape(-1, 320)
    rms = np.sqrt((frames**2).mean(axis=1))
    loud = rms[rms >= np.percentile(rms, 50)]
    return float(np.sqrt((loud**2).mean())) + 1e-9


def noise(scene, length):
    bed = scenes[scene]
    start = pick.randrange(len(bed) - length) if len(bed) > length else 0
    return np.resize(bed[start:], length)


def under(audio, scene, snr):
    bed = noise(scene, len(audio))
    return audio + bed * active_rms(audio) / (active_rms(bed) * 10 ** (snr / 20))


def save(variant, name, audio, text, meta):
    path = out / variant / f"{name}.wav"
    path.parent.mkdir(parents=True, exist_ok=True)
    soundfile.write(path, np.clip(audio, -1, 1).astype("float32"), rate, subtype="FLOAT")
    meta[variant][f"{name}.wav"] = text


meta = {variant: {} for variant in ["whisper", "normal", "whisper-faint", "whisper-cafe", "noise-5db", "noise-0db"]}
ears_meta = json.loads((ears / "meta.json").read_text())
whispered = {clip.removesuffix("_whisper"): info["text"] for clip, info in ears_meta.items() if info["style"] == "whisper"}
for stem, text in whispered.items():
    whisper = soundfile.read(ears / "whisper" / f"{stem}_whisper.wav", dtype="float32")[0]
    save("whisper", stem, whisper, text, meta)
    regular = ears / "normal" / f"{stem}_regular.wav"
    if regular.exists():
        save("normal", stem, soundfile.read(regular, dtype="float32")[0], text, meta)
    faint = whisper * 10 ** (-15 / 20)
    room = noise("DKITCHEN", len(faint))
    save("whisper-faint", stem, faint + room * 10 ** (-68 / 20) / active_rms(room), text, meta)
    save("whisper-cafe", stem, under(whisper, "PCAFETER", 10), text, meta)

rows = {row[1]: row[2] for row in csv.reader(open(tsv), delimiter="\t", quoting=csv.QUOTE_NONE)}
clips = sorted(rows)
pick.shuffle(clips)
names = sorted(scenes)
for index, clip in enumerate(clips[:180]):
    speech = soundfile.read(fleurs / clip, dtype="float32")[0]
    scene = names[index % len(names)]
    for snr in (5, 0):
        save(f"noise-{snr}db", f"{scene}-{Path(clip).stem}", under(speech, scene, snr), rows[clip], meta)

(out / "meta.json").write_text(json.dumps(meta, indent=1))
print({variant: len(items) for variant, items in meta.items()}, "scenes:", names)
