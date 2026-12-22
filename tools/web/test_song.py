"""Build a short private lobby fixture from the built-in original score."""

import hashlib
import io
import json
import sys
import wave
import zipfile
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[2] / "songs/dawnline/package"
DURATION_MS = 16125


def read(path):
    return json.loads((SOURCE / path).read_bytes())


def encode(doc):
    return json.dumps(doc, separators=(",", ":")).encode()


def fingerprint(data):
    return hashlib.sha256(data).hexdigest()


def package(path, full=False):
    if full:
        manifest = read("manifest.json")
        manifest["song"]["title"] = "Daybreak"
        with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
            for row in manifest["files"]:
                archive.write(SOURCE / row["file"], row["file"])
            archive.writestr("manifest.json", encode(manifest))
        return

    manifest = read("manifest.json")
    manifest["song"].update(title="Daybreak", duration_ms=DURATION_MS)
    manifest["parts"] = manifest["parts"][:1]
    stream = io.BytesIO()
    with wave.open(str(SOURCE / "audio.wav")) as src, wave.open(stream, "wb") as dst:
        dst.setparams(src.getparams())
        frames = src.getframerate() * DURATION_MS // 1000
        dst.writeframes(src.readframes(frames))
    audio = stream.getvalue()
    manifest["audio"].update(
        duration_ms=DURATION_MS, num_samples=frames, sha256=fingerprint(audio)
    )
    song = read("song.json")
    song.pop("preview")
    song["beats"] = [beat for beat in song["beats"] if beat["time_ms"] < DURATION_MS]
    song["sections"] = [s for s in song["sections"] if s["end_ms"] <= DURATION_MS]
    song["tempo"]["anchors"][-1].update(
        beat=[32, 0, 1], sample=frames, time_ms=DURATION_MS
    )
    files = {"audio.wav": audio, "song.json": encode(song)}
    manifest["maps"] = [row for row in manifest["maps"] if row["part"] == "full"]
    for row in manifest["maps"]:
        chart = read(row["file"])
        chart["notes"] = [
            n for n in chart["notes"] if n.get("end_time_ms", n["time_ms"]) < DURATION_MS
        ]
        data = encode(chart)
        files[row["file"]] = data
        row.update(notes=len(chart["notes"]), sha256=fingerprint(data))
    manifest["files"] = [
        {"file": key, "bytes": len(data), "sha256": fingerprint(data)}
        for key, data in files.items()
    ]
    with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for name, data in files.items():
            archive.writestr(name, data)
        archive.writestr("manifest.json", encode(manifest))


if __name__ == "__main__":
    package(sys.argv[1], "--full" in sys.argv[2:])
