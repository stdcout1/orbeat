"""Dawnline. Positions are swung sixteenths in 4/4; pitches are MIDI."""

from dataclasses import dataclass

RATE = 48000
BEAT = RATE // 2
BAR = 16
SIXTEENTH = BEAT // 4
SWING = BEAT // 40
DRUMS = ("kick", "snare", "hihat", "ride", "cymbal")
CHORDS = {
    "d": (38, 53, 57, 60, 64, 69),
    "a": (33, 53, 57, 60, 64, 67),
    "b": (34, 53, 57, 62, 65, 72),
    "c": (36, 52, 55, 57, 62, 67),
    "f": (41, 52, 57, 60, 65, 69),
    "g": (31, 53, 58, 62, 65, 69),
    "A": (33, 52, 55, 61, 64, 70),
}
SECTIONS = [
    ("Prism", "dabc", 0.45),
    ("Wheels", "ddacbbgc", 0.65),
    ("Dawnline", "ddbbffcc", 0.88),
    ("Float", "bagA", 0.27),
    ("Wheels II", "ddacbbgA", 0.67),
    ("Dawnline II", "ddbbffcc", 0.93),
    ("Blue hour", "ggddbbac", 0.28),
    ("Updraft", "gbAA", 0.61),
    ("Dawnline III", "ddbbffcc", 0.97),
    ("Over the edge", "bbcfggAA", 1.0),
    ("Wake", "dbcd", 0.38),
]
HARMONY = "".join(harmony for _, harmony, _ in SECTIONS)


def frame(step):
    return (step + 1) * SIXTEENTH + (step % 2) * SWING


FRAMES = frame(len(HARMONY) * BAR)


@dataclass(frozen=True)
class Note:
    voice: str
    step: int
    strength: float
    pitch: int = 0
    gate: int = 0

    @property
    def start(self):
        return frame(self.step)

    @property
    def end(self):
        return frame(self.step + self.gate)


HOOK = [
    [(0, 5, 69), (6, 2, 72), (9, 5, 76)],
    [(0, 7, 77), (10, 2, 76), (12, 2, 74), (14, 1, 72)],
    [(0, 9, 69), (12, 3, 65)],
    [(2, 3, 69), (6, 2, 72), (10, 4, 74)],
    [(0, 5, 72), (6, 2, 69), (9, 6, 67)],
    [(0, 3, 65), (4, 7, 64), (12, 3, 65)],
    [(0, 6, 67), (7, 2, 69), (10, 5, 74)],
    [(0, 2, 72), (3, 3, 69), (8, 6, 67)],
]
VERSE = [
    [(6, 4, 65), (12, 3, 64)],
    [(0, 10, 62)],
    [(2, 3, 64), (6, 5, 69)],
    [(0, 6, 67), (10, 4, 64)],
    [(0, 8, 65), (10, 3, 69)],
    [(4, 3, 72), (8, 7, 69)],
    [(0, 4, 67), (6, 6, 65)],
    [(0, 3, 64), (4, 4, 62)],
]
LIFT = [
    [(0, 5, 77), (6, 5, 74), (12, 2, 72)],
    [(0, 7, 69), (10, 4, 74)],
    [(0, 4, 76), (6, 3, 74), (10, 5, 72)],
    [(0, 10, 69), (12, 3, 72)],
    [(0, 8, 74), (10, 3, 77)],
    [(0, 10, 81), (12, 3, 79)],
    [(0, 7, 76), (8, 3, 73), (12, 3, 76)],
    [(0, 4, 79), (6, 2, 76), (10, 4, 73)],
]


def melody(bar):
    if 4 <= bar < 12 or 24 <= bar < 32:
        return VERSE[(bar - 4) % 20]
    for first in (12, 32, 52):
        if first <= bar < first + 8:
            if bar == 33:
                return [(0, 7, 81), (10, 2, 76), (12, 2, 74), (14, 1, 72)]
            if bar == 39:
                return [(0, 3, 72), (4, 3, 74), (8, 7, 79)]
            return HOOK[bar - first]
    if 60 <= bar < 68:
        return LIFT[bar - 60]
    return {
        20: [(0, 13, 69)],
        21: [(2, 11, 67)],
        22: [(0, 14, 65)],
        23: [(0, 7, 64)],
        42: [(2, 18, 69)],
        44: [(0, 19, 72)],
        46: [(0, 6, 76), (8, 10, 77)],
        47: [(4, 10, 79)],
        48: [(0, 13, 77)],
        49: [(0, 13, 74)],
        50: [(0, 19, 76)],
        68: [(0, 6, 69), (8, 6, 72)],
        69: [(0, 11, 74)],
        70: [(0, 5, 72), (6, 3, 69), (10, 4, 67)],
        71: [(0, 11, 62)],
    }.get(bar, [])


def bar_notes(bar, chord):
    notes = []
    root, *strings = CHORDS[chord]
    start = bar * BAR
    quiet = 20 <= bar < 24 or 40 <= bar < 48 or bar >= 68
    chorus = 12 <= bar < 20 or 32 <= bar < 40 or 52 <= bar < 68
    fill = bar in (7, 11, 19, 27, 31, 39, 47, 51, 59, 63, 67)

    def add(voice, step, velocity, pitch=0, gate=0):
        notes.append(Note(voice, start + step, velocity, pitch, gate))

    for step, gate, pitch in melody(bar):
        add("vocals", step, 0.97 if chorus or quiet else 0.74, pitch, gate)

    if bar in (3, 71):
        add("kick", 0, 0.95)
        add("bass", 0, 0.94, root, 6 if bar == 3 else 12)
        for pitch in strings[1:4]:
            add("guitar", 0, 0.88, pitch)
        if bar == 3:
            add("snare", 4, 0.95)
            add("guitar", 6, 0.82, 67)
        return notes

    if quiet:
        kicks = [0] if bar % 2 == 0 else []
        if bar == 40:
            kicks = []
        snares = [8] if bar in (21, 23, 45, 46, 47, 69) else []
        hats = [2, 6, 10, 14] if bar in (22, 23, 46, 47, 68) else []
    else:
        kicks = ([0, 6, 8, 11], [0, 3, 8, 14], [0, 6, 10], [0, 3, 8, 10])[bar % 4]
        if chorus:
            kicks = [0, 4, 8, 12] + ([14] if bar % 2 else [7])
        if bar == 0:
            kicks = [0, 8, 11]
        snares = [4, 12]
        hats = list(range(4 if bar == 0 else 0, 16, 2))
        if 4 <= bar < 12 or 24 <= bar < 32 or bar >= 48:
            hats += [5, 15]
    for i in kicks:
        add("kick", i, 1 if not i else (0.9 if i % 4 == 0 else 0.73))
    for i in snares:
        add("snare", i, 0.76 if quiet else 0.96)
    if fill:
        for i in [7, 10, 13, 14, 15] if bar in (11, 31, 51, 67) else [9, 14, 15]:
            add("snare", i, 0.4 if i in (7, 9, 13) else 0.78)
    elif bar % 2 and not quiet:
        add("snare", 10, 0.32)
    for i in hats:
        add("hihat", i, (0.74 if i % 4 == 2 else 0.43) if i % 2 == 0 else 0.3)
    if bar in (16, 17, 36, 37, 56, 57, 64, 65, 66, 67):
        for i in range(0, 16, 2):
            add("ride", i, 0.77 if i % 4 == 0 else 0.5)
    if bar in (19, 23, 31, 39, 47, 51, 59, 67):
        add("cymbal", 8 if bar == 19 else 12, 0.94, gate=24)

    pedals = (8, 12, 24, 34, 52, 66)
    if bar in pedals:
        assert HARMONY[bar + 1] == chord
        add("bass", 0, 0.95, root, 28)
    elif bar - 1 in pedals:
        add("bass", 14, 0.74, root + 12, 1)
    elif quiet:
        add("bass", 0, 0.72, root, 12)
    else:
        add("bass", 0, 0.94, root, 5 if bar % 2 == 0 else 6)
        add("bass", 6 if bar % 2 == 0 else 8, 0.81, root + 12, 2 if bar % 2 == 0 else 1)
        add("bass", 10, 0.87, root, 3)
        if bar % 2:
            add("bass", 14, 0.66, CHORDS[HARMONY[bar + 1]][0] - 1, 1)

    if bar % 2 == 0 or fill:
        add("guitar", 0, 0.86, root + 12)
        add("guitar", 0, 0.81, strings[3])
    if bar in (8, 12, 34, 52):
        add("guitar", 0, 0.8, root + 24)
    if bar in (7, 11, 33, 51):
        add("guitar", 14, 0.86, CHORDS[HARMONY[bar + 1]][0] + 11)
    if quiet:
        pattern = [4, 10] if bar % 2 == 0 else [0, 6, 12]
    elif bar < 4:
        pattern = [4, 6, 10, 14]
    elif chorus:
        pattern = [2, 3, 6, 8, 10, 11, 14] if bar % 2 == 0 else [0, 2, 5, 6, 9, 10, 14]
    else:
        pattern = [2, 6, 9, 12, 14] if bar % 2 == 0 else [0, 3, 6, 10, 13]
    for n, i in enumerate(pattern):
        if i == 0 and fill:
            continue
        order = (0, 2, 4, 3, 1, 3, 2) if bar % 2 == 0 else (3, 1, 2, 4, 2, 0, 1)
        pitch = strings[order[n]] + (12 if i % 2 or bar in (40, 41) else 0)
        add("guitar", i, 0.72 if i % 2 == 0 else 0.49, pitch)
    return notes


def arrangement():
    notes = [n for bar, chord in enumerate(HARMONY) for n in bar_notes(bar, chord)]
    return sorted(notes, key=lambda note: (note.step, note.voice, note.pitch))
