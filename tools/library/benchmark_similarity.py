import argparse
import json
import random
import statistics
import time
import timeit
import tracemalloc
from itertools import combinations
from pathlib import Path

from server import similarity

ROOT = Path(__file__).resolve().parents[2]
DAWNLINE = ROOT / "songs/dawnline/package"
FIXTURES = ROOT / "tests/fixtures/m2m"
CUTOFFS = (90, 92, 94, 95, 96, 97, 98, 99, 100)


def maps(package):
    result = {}
    for path in sorted((package / "maps").glob("*.json")):
        chart = json.loads(path.read_bytes())
        result[chart["id"]] = [(n["time_ms"], n["lane"]) for n in chart["notes"]]
    return result


def edits(notes):
    rng = random.Random(127)
    yield "offset", True, [(t + 10, lane) for t, lane in notes]
    yield "jitter", True, sorted((t + rng.randint(-12, 12), lane) for t, lane in notes)
    yield "typo", True, notes[: len(notes) // 2] + notes[len(notes) // 2 + 1 :]
    yield "retime", False, [(t + 32, lane) for t, lane in notes]


def authored(name, charts, tiers):
    for a, b in tiers:
        yield f"{name}/{a}-vs-{b}", False, charts, charts | {a: charts[b]}


def dawnline(transfer):
    charts = maps(DAWNLINE)
    sections = json.loads((DAWNLINE / "song.json").read_bytes())["sections"]
    hard = "full.hard"
    if not transfer:
        del charts[hard]
        for key, notes in charts.items():
            charts[key] = [
                (t, lane)
                for t, lane in notes
                if t >= sections[0]["end_ms"]
                and not sections[6]["start_ms"] <= t < sections[6]["end_ms"]
            ]
    tiers = [key for key in charts if key.startswith("full.")]
    pairs = (pair for pair in combinations(tiers, 2) if (hard in pair) == transfer)
    yield from authored("dawnline", charts, pairs)
    reordered = {
        key: sorted(notes, key=lambda note: (note[0], -note[1]))
        for key, notes in reversed(charts.items())
    }
    yield "dawnline/metadata", True, charts, dict(reversed(charts.items()))
    yield "dawnline/chord-order", True, charts, reordered
    for key in tiers:
        notes = charts[key]
        if (key == hard) == transfer:
            smaller = charts.copy()
            del smaller[key]
            yield f"dawnline/add-{key}", False, smaller, charts
            for name, duplicate, edited in edits(notes):
                yield (
                    f"dawnline/{key}/{name}",
                    duplicate,
                    charts,
                    charts | {key: edited},
                )
        for index in (0, 6) if transfer else (1, 3, 7):
            section = sections[index]
            start, end = section["start_ms"], section["end_ms"]
            prefix = f"dawnline/{key}/{section['label']}"
            cut = [note for note in notes if not start <= note[0] < end]
            yield f"{prefix}/cut", False, charts, charts | {key: cut}
            for name, limit in (("rewrite", end), ("two-seconds", start + 2000)):
                shifted = sorted(
                    (t + 62 if start <= t < limit else t, lane) for t, lane in notes
                )
                yield f"{prefix}/{name}", False, charts, charts | {key: shifted}


def fixtures(transfer):
    if transfer:
        keys = maps(FIXTURES / "keys/package")
        split = maps(FIXTURES / "split_v1/package")
        yield "fixture/keys-vs-split", False, keys, split
        tiers = [key for key in keys if key.startswith("full.")]
        yield from authored("keys", keys, combinations(tiers, 2))
    else:
        example = maps(FIXTURES / "example/package")
        tempo = maps(FIXTURES / "song_tempo_change/package")
        yield from authored("example", example, [("full.easy", "full.hard")])
        yield from authored(
            "tempo", tempo, [("full.easy", "full.normal"), ("full.hard", "full.expert")]
        )


def repeated(beats):
    for subdivision in (1, 2, 4):
        bar = beats * subdivision
        step = 500 // subdivision
        notes = [(100 + i * step, i % 4) for i in range(64 * bar)]
        prefix = f"repeat/{beats}-4/{subdivision}"
        for bars in (1, 4):
            short = notes[: bars * bar]
            for name, label, variant in edits(short):
                yield f"{prefix}/{bars}-bars/{name}", label, short, variant
        rng = random.Random(523)
        for bars in (4, 5, 6, 8):
            span = bars * bar
            slips = {i * span + rng.randrange(span) for i in range(len(notes) // span)}
            drop = [note for i, note in enumerate(notes) if i not in slips]
            typo = [(t, (lane + (i in slips)) % 4) for i, (t, lane) in enumerate(notes)]
            yield f"{prefix}/drops-{bars}", True, notes, drop
            yield f"{prefix}/typos-{bars}", True, notes, typo
        for bars in (1, 2, 4):
            accents = range(bar * bars - 1, len(notes), bar * bars)
            hook = [
                (t, (lane + (i in accents)) % 4) for i, (t, lane) in enumerate(notes)
            ]
            pickup = [(notes[i][0] + step // 2, 0) for i in accents]
            yield f"{prefix}/accents-{bars}", False, notes, hook
            yield f"{prefix}/pickups-{bars}", False, notes, sorted(notes + pickup)


def cases(transfer):
    yield from dawnline(transfer)
    yield from fixtures(transfer)
    for name, label, left, right in repeated(3 if transfer else 4):
        yield name, label, {"full.normal": left}, {"full.normal": right}


def measure(name, duplicate, left, right):
    coverage = 100 if left.keys() == right.keys() else 0
    veto = False
    for key in left.keys() & right.keys():
        matches, changed = similarity.map_overlap(left[key], right[key])
        size = max(len(left[key]), len(right[key]))
        if size:
            coverage = min(coverage, 100 * matches / size)
        veto |= changed
    predicted = coverage >= similarity.MIN_COVERAGE and not veto
    assert (
        similarity.similar(left, right) == similarity.similar(right, left) == predicted
    )
    return {"name": name, "duplicate": duplicate, "coverage": coverage, "veto": veto}


def confusion(rows, cutoff, guard):
    counts = {"tp": 0, "tn": 0, "fp": 0, "fn": 0}
    for row in rows:
        reject = row["coverage"] >= cutoff and not (guard and row["veto"])
        if reject:
            counts["tp" if row["duplicate"] else "fp"] += 1
        else:
            counts["fn" if row["duplicate"] else "tn"] += 1
    cost = 2 * counts["fp"] / (counts["fp"] + counts["tn"]) + counts["fn"] / (
        counts["fn"] + counts["tp"]
    )
    return {"cutoff": cutoff, "cost": cost, **counts}


def study(transfer):
    rows = [measure(*case) for case in cases(transfer)]
    return {
        "guarded": [confusion(rows, cutoff, True) for cutoff in CUTOFFS],
        "plain": [confusion(rows, cutoff, False) for cutoff in CUTOFFS],
        "cases": rows,
    }


def timing(size):
    notes = [(100 + i * 50, i % 4) for i in range(min(size, 10000))]
    left = {str(k): notes for k in range(size // len(notes))}
    right = {k: [(t + 5, lane) for t, lane in chart] for k, chart in left.items()}
    timer = timeit.Timer(
        lambda: similarity.similar(left, right), timer=time.process_time
    )
    runs = 5
    samples = timer.repeat(repeat=9, number=runs)
    tracemalloc.start()
    assert similarity.similar(left, right)
    _, peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    return {
        "notes": size,
        "median_cpu_ms": statistics.median(samples) * 1000 / runs,
        "peak_bytes": peak,
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--calibration-only", action="store_true")
    args = parser.parse_args()
    calibration = study(False)
    best = min(
        calibration["guarded"],
        key=lambda r: (r["cost"], abs(95 - r["cutoff"]), -r["cutoff"]),
    )
    report = {"calibration": calibration, "recommended": best["cutoff"]}
    if not args.calibration_only:
        report["transfer"] = study(True)
        report["timing"] = [timing(n) for n in (1000, 10000, 60000)]
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
