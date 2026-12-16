"""Prepare the local radio pack for the HarmonyOS build."""
import json
import os
import hashlib
import sqlite3
from pathlib import Path

root = Path(__file__).resolve().parents[1]
base = Path(os.environ["LOCALAPPDATA"]) / "GTAVI-Harmony/resources/base_packs"
metadata = []
for name in ('radio', 'music', 'npc'):
    pack = base / name
    out = root / "entry/src/main/resources/rawfile" / name
    out.mkdir(parents=True, exist_ok=True)
    manifest = json.loads((pack / "manifest.json").read_text(encoding="utf-8"))
    index = pack / "fp_index.bin"
    if manifest["format"] != "GSFPIDX1" or index.stat().st_size != manifest["fp_index_bytes"]:
        raise ValueError("Invalid radio pack")
    with sqlite3.connect((pack / "subtitles.sqlite").as_uri() + "?mode=ro", uri=True) as db:
        tracks = {n: dict(title=title, station=station or "", cues=[])
                  for n, title, station in db.execute("SELECT n,title,station_zh FROM tracks")}
        count = 0
        for n, a, b, src, zh in db.execute("SELECT n,a,b,src,zh FROM cue ORDER BY n,a"):
            tracks[n]["cues"].append(dict(start=a, end=b, en=src or "", zh=zh or ""))
            count += 1
    if len(tracks) != manifest["tracks"] or count != manifest["cues"]:
        raise ValueError("Subtitle metadata mismatch")
    # Read only the matching group on device.
    groups = {}
    for n, track in tracks.items():
        groups.setdefault(n // 100, {})[n] = track
    for group, items in groups.items():
        (out / f"{group}.json").write_text(json.dumps(items, ensure_ascii=False), encoding="utf-8")
    digest = hashlib.sha256(index.read_bytes()).hexdigest()[:16]
    with index.open("rb") as source:
        parts = 0
        while chunk := source.read(4 * 1024 * 1024):
            (out / f"index-{parts}.bin").write_bytes(chunk)
            parts += 1
    if name == "npc":
        dialog = (pack / "conversations.bin").read_bytes()
        if not dialog.startswith(b"GSCNV1"):
            raise ValueError("Invalid conversation database")
        (out / "dialog-0.bin").write_bytes(dialog)
    metadata.append(dict(name=name, version=digest, parts=parts, size=index.stat().st_size))
    print(f"{name}: {len(tracks)} tracks, {count} cues")
    
(out.parent / 'packs.json').write_text(json.dumps(metadata), encoding='utf-8')

