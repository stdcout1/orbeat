"""Build the Dawnline PCM master and m2m package from one performance."""

import json
import wave
from collections import Counter
from fractions import Fraction
from hashlib import sha256
from itertools import groupby
from pathlib import Path

from score import BAR, BEAT, DRUMS, FRAMES, HARMONY, RATE, SECTIONS, arrangement, frame
from synth import render

PACKAGE = Path(__file__).resolve().parents[2] / "songs/dawnline/package"
TIERS = ("easy", "normal", "hard", "expert")
DURATION = round(FRAMES * 1000 / RATE)


def stamp(step):
    sample = frame(step)
    beat = Fraction(sample - frame(0), BEAT)
    whole, fraction = divmod(beat, 1)
    return {
        "beat": [whole, fraction.numerator, fraction.denominator],
        "sample": sample,
        "time_ms": round(sample * 1000 / RATE),
    }


def document(kind):
    return {"format": "m2m-beatmap", "format_version": "1.2.0", "document": kind}


def song():
    last = len(HARMONY) * BAR
    tempo = {
        "kind": "constant",
        "anchors": [stamp(0), stamp(last - 4)],
        "time_signatures": [{"beat": [0, 0, 1], "numerator": 4, "denominator": 4}],
    }
    points = [dict(**stamp(0), bpm=120, beat_length_ms=500, meter=4)]
    beats = [
        dict(stamp(i), beat=i // 4, bar=i // BAR, beat_in_bar=(i // 4) % 4)
        for i in range(0, last, 4)
    ]
    sections = []
    step = 0
    for i, (label, chords, intensity) in enumerate(SECTIONS):
        start = stamp(step)["time_ms"]
        step += len(chords) * BAR
        sections.append(
            {
                "id": f"s{i}",
                "label": label,
                "intensity": intensity,
                "start_ms": start,
                "end_ms": stamp(step)["time_ms"],
            }
        )
    return dict(
        **document("song"),
        tempo=tempo,
        timing_points=points,
        beats=beats,
        sections=sections,
        preview={"start_ms": 24125, "end_ms": 40125},
    )


def instrument_id(voice):
    return ("drums." if voice in DRUMS else "") + voice + ".normal"


def row(note, lane, full=False):
    event = f"{note.voice}:{note.step}:{note.pitch}"
    part = "drums" if note.voice in DRUMS else note.voice
    hold = note.gate and not full
    result = dict(
        **stamp(note.step),
        type="hold" if hold else "tap",
        lane=lane,
        part=part,
        event=event,
        strength=note.strength,
    )
    if part == "drums":
        result["piece"] = note.voice
    else:
        result["pitch"] = note.pitch
    if hold:
        for field, value in stamp(note.step + note.gate).items():
            result["end_" + field] = value
    if full:
        result["from"] = {"map": instrument_id(note.voice), "event": event}
    return result


def race_notes(notes, difficulty):
    priority = ("kick", "snare", "vocals", "guitar", "bass", "cymbal", "ride", "hihat")
    result = []
    for step, group in groupby(notes, lambda n: n.step):
        chord = sorted(group, key=lambda n: (-n.strength, priority.index(n.voice)))
        if difficulty == 0 and step % 4:
            continue
        if difficulty == 1 and (step % 2 or chord[0].strength < 0.65):
            continue
        if difficulty == 2 and step % 2 and chord[0].strength < 0.55:
            continue
        if difficulty == 0:
            limit = 1
        elif step == 0 or difficulty == 1 and step % 8:
            limit = 2 if step % 4 == 0 else 1
        else:
            limit = 3
        lanes = set()
        for note in chord:
            if lanes and note.strength < (0.78 if difficulty == 1 else 0.58):
                break
            lane = priority.index(note.voice) % 4
            while lane in lanes:
                lane = (lane + 1) % 4
            result.append(row(note, lane, full=True))
            lanes.add(lane)
            if len(lanes) == limit:
                break
    return sorted(result, key=lambda n: (n["sample"], n["lane"]))


def maps(notes):
    for i, tier in enumerate(TIERS):
        yield (f"full.{tier}", "full", tier, 4, race_notes(notes, i))
    for voice in (*DRUMS, "bass", "guitar", "vocals"):
        rows = []
        track = [n for n in notes if n.voice == voice]
        for _, chord in groupby(track, lambda n: n.step):
            rows.extend(row(n, lane) for lane, n in enumerate(chord))
        part = "drums" if voice in DRUMS else voice
        yield (
            instrument_id(voice),
            part,
            "normal",
            1 + max(n["lane"] for n in rows),
            rows,
        )


def save(path, data):
    if "notes" in data:
        data = data.copy()
        rows = data.pop("notes")
        body = ",\n    ".join(json.dumps(n, separators=(",", ":")) for n in rows)
        text = (
            json.dumps(data, indent=2)[:-2]
            + ',\n  "notes": [\n    '
            + body
            + "\n  ]\n}"
        )
    else:
        text = json.dumps(data, indent=2)
    (PACKAGE / path).write_bytes((text + "\n").encode())
    return checksum(path)


def checksum(path):
    data = (PACKAGE / path).read_bytes()
    return {"file": path, "bytes": len(data), "sha256": sha256(data).hexdigest()}


def main():
    (PACKAGE / "maps").mkdir(parents=True, exist_ok=True)
    notes = arrangement()
    pcm = render(notes).tobytes()
    with wave.open(str(PACKAGE / "audio.wav"), "wb") as audio:
        audio.setparams((2, 2, RATE, FRAMES, "NONE", "not compressed"))
        audio.writeframes(pcm)
    files = [checksum("audio.wav"), save("song.json", song())]
    summaries = []
    for name, part, tier, lanes, rows in maps(notes):
        full = part == "full"
        meta = {
            "id": name,
            "part": part,
            "tier": tier,
            "level": TIERS.index(tier) + 1,
            "difficulty_index": TIERS.index(tier) if full else 0,
            "time_basis": "grid",
        }
        if part == "drums":
            meta["piece"] = name.split(".")[1]
        scheme = "single" if lanes == 1 else "keys"
        chart = dict(
            **document("map"),
            **meta,
            lanes={"count": lanes, "scheme": scheme},
            notes=rows,
        )
        entry = save(f"maps/{name}.json", chart)
        files.append(entry)
        holds = sum(n["type"] == "hold" for n in rows)
        length = max(1, (rows[-1]["time_ms"] - rows[0]["time_ms"]) / 1000)
        sources = sorted({n["from"]["map"] for n in rows if "from" in n})
        summaries.append(
            dict(
                **meta,
                file=entry["file"],
                sha256=entry["sha256"],
                lane_count=lanes,
                notes=len(rows),
                holds=holds,
                nps=round(len(rows) / length, 4),
                derived_from=sources,
            )
        )
        masses = Counter(n["time_ms"] for n in rows)
        print(
            name,
            len(rows),
            "notes,",
            holds,
            "holds,",
            len(masses),
            "onsets,",
            sorted(Counter(masses.values()).items()),
        )
    manifest = dict(
        **document("manifest"),
        song={"title": "Dawnline", "artist": "Orbeat", "duration_ms": DURATION},
        audio={
            "file": "audio.wav",
            "encoding": "wav",
            "sample_rate": RATE,
            "channels": 2,
            "num_samples": FRAMES,
            "duration_ms": DURATION,
            "sha256": files[0]["sha256"],
            "pcm_sha256": sha256(pcm).hexdigest(),
        },
        timing={
            "unit": "ms",
            "origin": "first PCM frame",
            "rounding": "half to even",
            "max_rounding_error_ms": 0.5,
            "sync_reference": "attack_start",
            "sync_bias_ms": 0,
        },
        song_file="song.json",
        parts=[
            {"id": "full", "tiers": TIERS},
            {"id": "drums", "tiers": ["normal"], "pieces": DRUMS},
        ]
        + [{"id": p, "tiers": ["normal"]} for p in ("bass", "guitar", "vocals")],
        maps=summaries,
        files=files,
    )
    print(save("manifest.json", manifest))


if __name__ == "__main__":
    main()
