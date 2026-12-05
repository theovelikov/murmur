import json
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

import numpy as np

here = Path(__file__).parent
out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
rate = 16_000
voices = ["Samantha", "Daniel", "Karen"]
rng = np.random.default_rng(7)
scratch = Path(tempfile.mkdtemp())


def speak(text, voice):
    aiff, wav = scratch / "say.aiff", scratch / "say.wav"
    subprocess.run(["say", "-v", voice, "-o", str(aiff), text], check=True)
    subprocess.run(["afconvert", "-f", "WAVE", "-d", f"LEI16@{rate}", "-c", "1", str(aiff), str(wav)], check=True)
    with wave.open(str(wav)) as w:
        audio = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
    voiced = np.flatnonzero(np.abs(audio) > 0.01)
    return audio[voiced[0]:voiced[-1] + 1] if len(voiced) else audio


def write(path, audio):
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes((np.clip(audio, -1, 1) * 32767).astype(np.int16).tobytes())


def rms(audio):
    return float(np.sqrt(np.mean(audio**2)))


def silence(seconds):
    return np.zeros(int(seconds * rate), dtype=np.float32)


babble_lines = [
    "So I told him we would get there around eight, but traffic was terrible and the whole thing ran late.",
    "Did you see the game last night? I could not believe that last play, honestly it was unreal.",
    "We should probably order more coffee for the office, we are almost out again this week.",
]
babble = sum(np.resize(speak(line, voice), rate * 30) for line, voice in zip(babble_lines, ["Fred", "Moira", "Tessa"]))
babble = babble / rms(babble)


def variants(speech):
    speech = speech / rms(speech) * 0.05
    padded = np.concatenate([silence(0.8), speech, silence(0.8)])
    quiet_speech = speech / rms(speech) * 0.004
    hiss = rng.normal(0, 0.0004, len(padded)).astype(np.float32)
    quiet = np.concatenate([silence(0.8), quiet_speech, silence(0.8)]) + hiss
    start = rng.integers(0, len(babble) - len(padded))
    noisy = padded + babble[start:start + len(padded)] * rms(speech) / 10 ** (10 / 20)
    quick = np.concatenate([speech, silence(0.15)])
    return {"clean": padded, "quiet": quiet, "noisy": noisy, "quick": quick}


meta = {}
rows = [line.rstrip("\n").split("\t") for line in (here / "phrases.tsv").read_text().splitlines() if line.strip()]
for index, (category, spoken, expected) in enumerate(rows):
    for voice in voices:
        for variant, audio in variants(speak(spoken, voice)).items():
            name = f"{category}-{index:02d}-{voice}-{variant}.wav"
            write(out / name, audio)
            meta[name] = {"category": category, "voice": voice, "variant": variant, "spoken": spoken,
                          "expected": [alt.strip().replace("\\n", "\n") for alt in expected.split("||")]}
(out / "meta.json").write_text(json.dumps(meta, indent=1))
print(f"{len(meta)} clips from {len(rows)} phrases")
