import unittest

from similarity import similar


def pattern(count, step=250):
    return [(step * i, i % 4) for i in range(count)]


def relane(notes, indices):
    return [
        (t, (lane + 1) % 4 if i in indices else lane)
        for i, (t, lane) in enumerate(notes)
    ]


class SimilarityTests(unittest.TestCase):
    def compare(self, left, right, expected):
        a = {"full.normal": left}
        b = {"full.normal": right}
        self.assertIs(similar(a, b), expected)
        self.assertIs(similar(b, a), expected)

    def test_chords_can_reorder_and_jitter_across_lanes(self):
        original = [(100, 0), (100, 1), (110, 0), (200, 3)]
        self.compare(original, [(88, 0), (101, 0), (112, 1), (188, 3)], True)
        self.compare(original, [(88, 0), (101, 0), (113, 1), (188, 3)], False)
        self.compare(original, [(88, 0), (101, 0), (112, 2), (188, 3)], False)

    def test_matching_consumes_the_earliest_compatible_note_only_once(self):
        original = [(100, 0), (110, 0)]
        self.compare(original, [(90, 0), (101, 0)], True)
        self.compare(original, [(105, 0), (150, 0)], False)
        self.compare(original, [(87, 0), (105, 0)], False)

    def test_every_difficulty_and_part_counts_independently(self):
        main = {"full.normal": pattern(1000)}
        alternate = {"full.easy": pattern(10), "bass.normal": []}
        self.assertTrue(similar(main | alternate, alternate | main))
        self.assertFalse(similar(main, main | alternate))
        self.assertFalse(similar(main | alternate, main))
        for key in alternate:
            with self.subTest(key=key):
                changed = main | alternate | {key: pattern(9)}
                self.assertFalse(similar(main | alternate, changed))

    def test_coverage_is_inclusive_and_uses_the_longer_chart(self):
        notes = pattern(100)
        slips = {0, 9, 20, 29, 42, 54, 65, 85}
        for expected, edits in ((True, slips), (False, slips | {97})):
            with self.subTest(edits=edits):
                self.compare(notes, relane(notes, edits), expected)
                self.compare(
                    notes, [n for i, n in enumerate(notes) if i not in edits], expected
                )

    def test_short_charts_cannot_round_away_a_different_route(self):
        self.compare(pattern(3), pattern(2), False)
        self.compare(pattern(12), relane(pattern(12), {6}), False)
        self.compare(pattern(13), relane(pattern(13), {6}), True)

    def test_local_rewrites_survive_even_on_a_long_repeated_chart(self):
        notes = pattern(10000, step=50)
        self.compare(notes, relane(notes, {0, 1, 4, 7}), False)
        self.compare(notes, notes[:5000] + notes[5004:], False)
        self.compare(notes, relane(notes, {0, 1, 4}), True)

    def test_sparse_intro_is_not_a_single_chord_correction(self):
        notes = pattern(200, step=500)
        self.compare(notes, notes[2:], False)
        self.compare(notes, [(0, 1), (0, 2), *notes], True)

    def test_periodic_accents_and_added_pickups_survive(self):
        notes = pattern(128)
        accents = {31, 63, 95, 127}
        self.compare(notes, relane(notes, accents), False)
        pickups = [(notes[i][0] + 125, 1) for i in accents]
        self.compare(notes, sorted(notes + pickups), False)
