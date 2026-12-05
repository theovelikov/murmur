import json
import subprocess
import sys
from pathlib import Path

import pyarrow.parquet as pq

shards, transcripts, out = Path(sys.argv[1]), json.load(open(sys.argv[2])), Path(sys.argv[3])
styles = {"whisper": "whisper", "regular": "normal"}
meta = {}
for shard in sorted(shards.glob("*.parquet")):
    table = pq.read_table(shard)
    for name, audio in zip(table.column("name").to_pylist(), table.column("audio").to_pylist()):
        speaker, file = name.split("/")
        stem = file.rsplit("_", 1)[0]
        style = next((label for key, label in styles.items() if stem.endswith("_" + key)), None)
        if style is None or stem not in transcripts:
            continue
        clip = f"{speaker}-{stem}"
        source = out / "ogg" / f"{clip}.ogg"
        source.parent.mkdir(parents=True, exist_ok=True)
        source.write_bytes(audio)
        target = out / style / f"{clip}.wav"
        target.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", str(source), "-ac", "1", "-ar", "16000", "-c:a", "pcm_f32le", str(target)], check=True)
        meta[clip] = {"style": style, "text": transcripts[stem]}
(out / "meta.json").write_text(json.dumps(meta, indent=1))
print({style: sum(1 for m in meta.values() if m["style"] == style) for style in styles.values()})
