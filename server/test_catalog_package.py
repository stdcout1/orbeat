import hashlib
import io
import json
import struct
import unittest
import zipfile

from catalog_package import validate_package
from orbeat import valid_offer

EASY = "maps/full.easy.json"
HARD = "maps/full.hard.json"


def sha(data):
    return hashlib.sha256(data).hexdigest()


def document(kind, **fields):
    return {"format": "m2m-beatmap", "format_version": "1.2.0", "document": kind, **fields}


def song(title="Synthetic", seconds=1, tone=0):
    frames = 8000 * seconds
    wav = struct.pack(
        "<4sI8sIHHIIHH4sI",
        b"RIFF",
        frames * 2 + 36,
        b"WAVEfmt ",
        16,
        1,
        1,
        8000,
        16000,
        2,
        16,
        b"data",
        frames * 2,
    ) + bytes([tone]) * (frames * 2)
    anchors = [{"beat": [i, 0, 1], "sample": i * 4000} for i in (0, 1)]
    manifest = document(
        "manifest",
        song={"title": title, "duration_ms": seconds * 1000},
        audio={"file": "audio.wav", "sample_rate": 8000, "num_samples": frames, "channels": 1},
        timing={},
        maps=[],
    )
    files = {
        "manifest.json": manifest,
        "audio.wav": wav,
        "song.json": document(
            "song", tempo={"time_signatures": [], "anchors": anchors}, timing_points=[], beats=[]
        ),
    }
    for tier in ("easy", "hard"):
        identity = {"id": "full." + tier, "part": "full", "tier": tier, "level": 1}
        path = "maps/full." + tier + ".json"
        notes = [{"type": "tap", "time_ms": 125, "sample": 1000, "lane": 1}]
        manifest["maps"].append(dict(identity, file=path, notes=1, lane_count=4))
        files[path] = document("map", **identity, lanes={"count": 4, "scheme": "keys"}, notes=notes)
    return files


def seal(files):
    manifest = files["manifest.json"]
    rows = []
    for path, contents in files.items():
        if path != "manifest.json":
            data = contents if isinstance(contents, bytes) else json.dumps(contents).encode()
            rows.append({"file": path, "sha256": sha(data), "bytes": len(data)})
    manifest["files"] = rows
    return files


def key(digest, map_id="full.easy"):
    return sha(f"race3:{digest}:{map_id}".encode())


def pack(files, compression=zipfile.ZIP_DEFLATED):
    stream = io.BytesIO()
    manifest = files["manifest.json"]
    digest = sha(json.dumps(manifest).encode())
    with zipfile.ZipFile(stream, "w", compression=compression) as archive:
        archive.writestr("maps/", b"")
        for path, contents in files.items():
            archive.writestr(
                path, contents if isinstance(contents, bytes) else json.dumps(contents)
            )
    data = stream.getvalue()
    offer = {
        "title": manifest["song"]["title"],
        "map_id": "full.easy",
        "duration_ms": manifest["song"]["duration_ms"],
        "digest": digest,
        "key": key(digest),
        "size": len(data),
        "sha256": sha(data),
    }
    return data, offer


class PackageTests(unittest.TestCase):
    def reject(self, files, refresh=True):
        data, offer = pack(seal(files) if refresh else files)
        self.assertTrue(valid_offer(offer))
        with self.assertRaises(ValueError):
            validate_package(io.BytesIO(data), offer)

    def test_all_playable_tiers_and_real_audio_hash(self):
        files = song()
        files[HARD]["notes"][0].update(type="hold", end_time_ms=500, end_sample=4000)
        files["manifest.json"]["maps"][1]["holds"] = 1
        data, offer = pack(seal(files))
        digest, notes = validate_package(io.BytesIO(data), offer)
        self.assertEqual(digest, sha(files["audio.wav"]))
        self.assertEqual(notes, {"full.easy": [(125, 1)], "full.hard": [(125, 1)]})

    def test_all_members_must_be_declared_and_match_hashes(self):
        for path in ("audio.wav", "song.json", EASY, HARD):
            with self.subTest(path=path):
                files = seal(song())
                row = next(r for r in files["manifest.json"]["files"] if r["file"] == path)
                row["sha256"] = "0" * 64
                self.reject(files, refresh=False)
                files = seal(song())
                del files[path]
                self.reject(files, refresh=False)
        for path in (
            "../escape",
            "maps/con.json",
            "maps/x.json",
            "preview.html",
            "audio.wav.import",
            "world.cfg",
        ):
            with self.subTest(path=path):
                files = song()
                files[path] = b"extra"
                self.reject(files)

    def test_bad_metadata_and_unsafe_documents(self):
        for update in (
            {"format_version": "2.0.0"},
            {"document": "song"},
            {"pitch": [{}]},
            {"stems": [{}]},
            {"song_file": "../song.json"},
            {"band": {"slots": [{"maps": ["other"]}]}},
            {"parts": [{"id": "full", "sync": {"bias_ms": 10}}]},
            {"artist": "bad\u202euser"},
            {"value": 2**53},
            {"value": float("nan")},
            {"value": "x" * 65537},
            {"value": "\ud800"},
        ):
            with self.subTest(field=list(update)):
                files = song()
                files["manifest.json"].update(update)
                self.reject(files)
        valid = json.dumps(song()[HARD]).encode()
        for raw in (
            b"\xff" + valid,
            b'{"level":2,' + valid[1:],
            b'{"deep":' + b"[" * 70 + b"]" * 70 + b"," + valid[1:],
            b" " * 2**21 + valid,
        ):
            files = song()
            files[HARD] = raw
            self.reject(files)

    def test_wave_header_and_audio_metadata(self):
        for offset in (0, 4, 8, 12, 16, 20, 22, 24, 28, 32, 34, 36, 40):
            with self.subTest(offset=offset):
                files = song()
                data = bytearray(files["audio.wav"])
                data[offset] ^= 1
                files["audio.wav"] = bytes(data)
                self.reject(files)
        for update in (
            {"encoding": "ogg"},
            {"channels": True},
            {"num_samples": 8001},
            {"duration_ms": 999},
            {"sha256": "0" * 64},
        ):
            files = song()
            files["manifest.json"]["audio"].update(update)
            self.reject(files)

    def test_validate_even_unselected_charts(self):
        for update in (
            {"type": "hold"},
            {"type": "slide"},
            {"beat": [1, 2, 4]},
            {"lane": 4},
            {"lane": False},
            {"time_ms": 1000, "sample": 8000},
            {"sample": 2000},
            {"time_ms": 125.5},
            {"end_sample": None},
            {"from": {"map": "full.easy"}},
            {"strength": "bad"},
            {"release_window_ms": [1]},
        ):
            with self.subTest(update=update):
                files = song()
                files[HARD]["notes"][0].update(update)
                self.reject(files)
        for update in (
            {"id": "full.easy"},
            {"tier": "normal"},
            {"notes": 3},
            {"level": 2},
            {"lane_count": 5},
            {"sha256": "a" * 64},
        ):
            files = song()
            files["manifest.json"]["maps"][1].update(update)
            self.reject(files)
        for times in ([125, 125], [250, 125], range(65)):
            files = song()
            files[HARD]["notes"] = [{"type": "tap", "time_ms": t, "lane": 0} for t in times]
            files["manifest.json"]["maps"][1]["notes"] = len(times)
            self.reject(files)

    def test_timing_grid(self):
        for update in (
            {"sample": 0},
            {"sample": 8009},
            {"beat": [6, 0, 1]},
            {"beat": [0, 0, 1]},
            {"beat": [1, 0, 0]},
        ):
            files = song()
            files["song.json"]["tempo"]["anchors"][1].update(update)
            self.reject(files)
        files = song()
        files["song.json"]["beats"] = [{"beat": 1, "bar": 1, "beat_in_bar": 1, "time_ms": 100}] * 2
        self.reject(files)

    def test_ambiguous_zip_or_hidden_deflate_expansion(self):
        raw, offer = pack(seal(song()))
        central = raw.index(b"PK\x01\x02", raw.index(b"PK\x01\x02") + 4)
        (offset,) = struct.unpack_from("<I", raw, central + 42)
        for changes in (
            [(offset + 30, b"X")],
            [(central + 38, struct.pack("<I", 0xA1FF0000))],
            [(central + 24, struct.pack("<I", 1)), (offset + 22, struct.pack("<I", 1))],
            [(central + 8, b"\x01"), (offset + 6, b"\x01")],
            [(len(raw) - 12, b"\x61")],
            [(central + 16, b"\x00" * 4), (offset + 14, b"\x00" * 4)],
            [(len(raw), b"extra")],
        ):
            with self.subTest(changes=changes):
                data = bytearray(raw)
                for pos, value in changes:
                    data[pos : pos + len(value)] = value
                with self.assertRaises(ValueError):
                    validate_package(
                        io.BytesIO(data), dict(offer, size=len(data), sha256=sha(data))
                    )
