import json
import math
import re
import struct
import unicodedata
import zlib

from catalog_zip import MAP_PATH, index, require

MAX_NUMBER = 2**53 - 1
MAX_JSON_DELIMITERS = 250_000
MAX_NOTES = 10_000
TIERS = ("easy", "normal", "hard", "expert")


def unique_fields(pairs):
    result = dict(pairs)
    require(len(result) == len(pairs))
    return result


def number(value):
    return type(value) in (int, float) and abs(value) <= MAX_NUMBER


def integer(value):
    require(number(value) and value == int(value))
    return int(value)


def array(value):
    require(isinstance(value, list))
    return value


def check_json(value, depth=0):
    if isinstance(value, (dict, list)):
        require(depth < 64)
        for item in value:
            check_json(item, depth + 1)
            if isinstance(value, dict):
                check_json(value[item], depth + 1)
    elif isinstance(value, str):
        require(len(value.encode()) <= 65_536)
        if not value.isprintable():
            require(
                all(unicodedata.category(c) not in ("Cc", "Cf", "Cs", "Zl", "Zp") for c in value)
            )
    elif value is not None and type(value) is not bool:
        require(number(value))


def document(spool, entry, digest, stage):
    data = entry.read(spool, digest, entry.size)
    require(data.count(b",") + data.count(b"[") + data.count(b"{") <= MAX_JSON_DELIMITERS)
    doc = json.loads(data.decode("utf-8"), object_pairs_hook=unique_fields)
    check_json(doc)
    require(doc["format"] == "m2m-beatmap" and doc["document"] == stage)
    require(re.fullmatch(r"1\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", doc["format_version"]))
    return doc


def sync(reference, bias):
    require((reference is None or isinstance(reference, str)) and number(bias))
    return reference, bias


def sync_point(row):
    return sync(row.get("reference"), row.get("bias_ms", 0))


def check_parts(manifest, ids):
    timing = manifest["timing"]
    default = sync(timing.get("sync_reference"), timing.get("sync_bias_ms", 0))
    overrides = {key: sync_point(row) for key, row in timing.get("sync_per_part", {}).items()}
    for part in array(manifest.get("parts", [])):
        require(isinstance(part["id"], str) and part.get("stem") is None)
        if "sync" in part:
            require(sync_point(part["sync"]) == overrides.get(part["id"], default))
    for slot in array(manifest.get("band", {}).get("slots", [])):
        require(slot.get("stem") is None and slot.get("microphone") is None)
        require(all(key in ids for key in array(slot["maps"])))


def check_audio(spool, entry, digest, audio, duration):
    require(audio["file"] == "audio.wav" and audio.get("encoding", "wav") == "wav")
    require(audio.get("sha256", digest) == digest)
    require(integer(audio.get("duration_ms", duration)) == duration)
    rate = integer(audio["sample_rate"])
    require(8000 <= rate <= 96_000)
    header = entry.read(spool, digest, 44)
    channels = struct.unpack_from("<H", header, 22)[0]
    require(channels in (1, 2) and integer(audio.get("channels", channels)) == channels)
    width = channels * 2
    size = entry.size - 44
    frames = size // width
    require(size == frames * width and integer(audio.get("num_samples", frames)) == frames)
    require(abs(frames * 1000 - duration * rate) <= rate)
    require(
        header
        == struct.pack(
            "<4sI8sIHHIIHH4sI",
            b"RIFF",
            entry.size - 8,
            b"WAVEfmt ",
            16,
            1,
            channels,
            rate,
            rate * width,
            width,
            16,
            b"data",
            size,
        )
    )
    return rate, frames


def beat(value):
    whole, numerator, denominator = map(integer, array(value))
    require(0 <= numerator < denominator and math.gcd(numerator, denominator) == 1)
    return whole + numerator / denominator


def timestamp(row, rate, duration, prefix=""):
    ms = integer(row[prefix + "time_ms"])
    require(0 <= ms <= duration)
    if prefix + "sample" in row:
        sample = integer(row[prefix + "sample"])
        require(sample >= 0 and abs(ms - sample * 1000 / rate) <= 0.501)
    return ms


def check_timing(song, rate, duration):
    tempo = song["tempo"]
    anchors = array(tempo["anchors"])
    require(len(anchors) >= 2)
    array(tempo["time_signatures"])
    array(song["timing_points"])
    last_ms, last_position = -1, 0
    for row in anchors:
        ms = integer(row["sample"]) * 1000 / rate
        position = beat(row["beat"])
        require(last_ms < ms <= duration + 1 and ms >= 0 and abs(position) <= 100_000)
        if "time_ms" in row:
            timestamp(row, rate, duration + 1)
        if last_ms >= 0:
            require(10 <= (position - last_position) * 60_000 / (ms - last_ms) <= 600)
        last_ms, last_position = ms, position
    last_ms = -1
    for row in array(song["beats"]):
        for name in ("beat", "bar", "beat_in_bar"):
            integer(row[name])
        ms = timestamp(row, rate, duration)
        require(ms > last_ms)
        last_ms = ms
    for row in array(song.get("sections", [])):
        require(0 <= integer(row["start_ms"]) < integer(row["end_ms"]) <= duration)
        if "intensity" in row:
            require(number(row["intensity"]) and 0 <= row["intensity"] <= 1)


def check_note(note):
    require(note["type"] in ("tap", "hold"))
    for key in ("end_time_ms", "end_sample"):
        if key in note:
            integer(note[key])
    for key in ("beat", "end_beat"):
        if key in note:
            beat(note[key])
    for key in ("piece", "part", "event", "end_kind"):
        require(isinstance(note.get(key, ""), str))
    for key in ("strength", "pitch"):
        require(number(note.get(key, 0)))
    if "from" in note:
        require(isinstance(note["from"]["map"], str) and isinstance(note["from"]["event"], str))
    if "release_window_ms" in note:
        window = array(note["release_window_ms"])
        require(len(window) == 2)
        for value in window:
            integer(value)


def identity(row):
    require(isinstance(row["part"], str) and isinstance(row["tier"], str))
    require(row.get("piece") is None or isinstance(row["piece"], str))
    require(
        number(row["level"])
        and ("time_basis" not in row or row["time_basis"] in ("grid", "measured"))
    )
    return (
        row["id"],
        row["part"],
        row["tier"],
        row.get("piece") or "",
        row["level"],
        row.get("time_basis"),
    )


def check_map(doc, summary, rate, duration, frames):
    require(identity(doc) == identity(summary))
    require(number(summary.get("nps", 0)))
    lanes = doc["lanes"]
    count = integer(lanes["count"])
    require(1 <= count <= 32 and count == integer(summary["lane_count"]))
    require(isinstance(lanes["scheme"], str))
    require(all(name is None or isinstance(name, str) for name in array(lanes.get("names", []))))
    notes = array(doc["notes"])
    require(len(notes) == integer(summary["notes"]) <= MAX_NOTES)
    playable = (
        doc["part"] == "full"
        and not doc.get("piece")
        and doc["tier"] in TIERS
        and doc["id"] == "full." + doc["tier"]
        and count == 4
        and bool(notes)
    )
    holds = 0
    ends = [-1] * count
    onsets = []
    for note in notes:
        check_note(note)
        start = timestamp(note, rate, duration)
        if "sample" in note and frames is not None:
            require(note["sample"] < frames)
        else:
            require(start < duration)
        lane = integer(note["lane"])
        require(0 <= lane < count and (not playable or start > ends[lane]))
        require(not onsets or start >= onsets[-1][0])
        require(len(onsets) < 64 or start - onsets[-64][0] >= 1000)
        end = start
        if note["type"] == "hold":
            end = timestamp(note, rate, duration, "end_")
            require(end > start)
            holds += 1
        ends[lane] = end
        onsets.append((start, lane))
    require(holds == integer(summary.get("holds", 0)))
    return onsets if playable else None


def read_package(spool, offer):
    entries = index(spool, offer)
    manifest = document(spool, entries.pop("manifest.json"), offer["digest"], "manifest")
    require(manifest.get("song_file", "song.json") == "song.json")
    require(manifest.get("stems", []) == [] and manifest.get("pitch", []) == [])
    song = manifest["song"]
    duration = integer(song["duration_ms"])
    require(duration == offer["duration_ms"] and song["title"] == offer["title"])
    require(song.get("artist") is None or isinstance(song["artist"], str))
    if song.get("source_file") is not None:
        require(
            re.fullmatch(r"[^/\\:]+", song["source_file"])
            and song["source_file"] not in (".", "..")
        )
    sums = {}
    for row in array(manifest["files"]):
        path = row["file"]
        require(path not in sums and path in entries)
        require(integer(row.get("bytes", entries[path].size)) == entries[path].size)
        sums[path] = row["sha256"]
    require(sums.keys() == entries.keys())
    audio = manifest["audio"]
    audio_hash = sums.pop("audio.wav")
    rate, frames = check_audio(spool, entries["audio.wav"], audio_hash, audio, duration)
    check_timing(
        document(spool, entries["song.json"], sums.pop("song.json"), "song"), rate, duration
    )
    charts = {}
    ids = set()
    total = 0
    for row in array(manifest["maps"]):
        key, path = row["id"], row["file"]
        require(re.fullmatch(r"[a-z0-9][a-z0-9_.-]{0,79}", key) and key not in ids)
        ids.add(key)
        require(MAP_PATH.fullmatch(path) and path in sums)
        digest = sums.pop(path)
        require(row.get("sha256", digest) == digest)
        total += integer(row["notes"])
        require(total <= 60_000)
        doc = document(spool, entries[path], digest, "map")
        notes = check_map(doc, row, rate, duration, frames if "num_samples" in audio else None)
        if notes:
            charts[key] = notes
    require(not sums and offer["map_id"] in charts)
    check_parts(manifest, ids)
    return audio_hash, charts


def validate_package(spool, offer):
    try:
        return read_package(spool, offer)
    except (TypeError, KeyError, AttributeError, RecursionError, struct.error, zlib.error) as error:
        raise ValueError from error
