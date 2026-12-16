"""Prepare verified police resources, retaining a single seekable waveform bank."""
import array
import hashlib
import json
import os
from pathlib import Path
import sqlite3
import zipfile

cache = Path(os.environ["LOCALAPPDATA"]) / "GTAVI-Harmony/resources"
archive = cache / "police_pack.zip"
expected = "abaf4c7a00a527493d84e43d99b2c3a21cbfcda61f1878af184e16807331525f"
root = Path(__file__).resolve().parents[1]
out = root / "entry/src/main/resources/rawfile/police"
out.mkdir(parents=True, exist_ok=True)
marker = out / "pack.json"
if marker.exists() and json.loads(marker.read_text())["version"] == expected[:16]:
    print("Police pack already prepared")
    raise SystemExit

with archive.open("rb") as source:
    if hashlib.file_digest(source, "sha256").hexdigest() != expected:
        raise ValueError("Police pack checksum failed")
with zipfile.ZipFile(archive) as bundle:
    for name in ("fp_index.bin", "spectral.packets.bin", "spectral.entries.bin",
                 "dct.entries.bin", "dct.packets.bin", "subtitles.sqlite"):
        bundle.extract(name, cache / "police")
source = cache / "police"
files = []
def split(path):
    with path.open("rb") as stream:
        count = 0
        while chunk := stream.read(4 * 1024 * 1024):
            (out / f"{path.name}-{count}.bin").write_bytes(chunk)
            count += 1
    files.append(dict(name=path.name, parts=count, size=path.stat().st_size))

for name in ("fp_index.bin", "spectral.packets.bin", "spectral.entries.bin", "dct.entries.bin"):
    split(source / name)
waveforms = source / "dct.packets.bin"
import shutil
shutil.copyfile(waveforms, out / waveforms.name)
with sqlite3.connect((source / "subtitles.sqlite").as_uri() + "?mode=ro", uri=True) as db:
    maximum = db.execute("SELECT max(n) FROM tracks").fetchone()[0]
    durations = array.array('d', [0]) * (maximum + 1)
    canon = array.array('I', [0]) * (maximum + 1)
    for n, dur, cid in db.execute("SELECT n,duration,canon_id FROM tracks"):
        durations[n] = dur or 0
        canon[n] = cid or 0
    (source / "durations.bin").write_bytes(durations.tobytes())
    split(source / "durations.bin")
    for i in range(0, len(canon), 4096):
        (out / f"map-{i//4096}.bin").write_bytes(canon[i:i+4096].tobytes())
    group = -1
    rows = {}
    def flush():
        if rows:
            (out / f"cue-{group}.json").write_text(
                json.dumps(rows, ensure_ascii=False, separators=(',', ':')), encoding="utf-8")
    for cid, start, end, en, zh in db.execute("SELECT canon_id,a,b,src,zh FROM cue ORDER BY canon_id,a"):
        if group != cid // 512:
            flush()
            rows = {}
            group = cid // 512
        rows.setdefault(cid, []).append(dict(start=start, end=end, en=en or "", zh=zh or ""))
    flush()
    print("Police tracks",maximum,"cue groups",group+1)
marker.write_text(json.dumps(dict(version=expected[:16], files=files, waveSize=waveforms.stat().st_size)))
