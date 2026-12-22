from collections import defaultdict, deque
from itertools import pairwise

Chart = list[tuple[int, int]]
Maps = dict[str, Chart]

JITTER_MS = 12
MIN_COVERAGE = 92
SECTION_NOTES = 8
SECTION_MISSES = 4
SPARSE_BEAT_MS = 500


def _changed_section(notes: Chart, hits: bytearray) -> bool:
    misses = deque(maxlen=SECTION_MISSES)
    for index, hit in enumerate(hits):
        if hit:
            continue
        if (
            misses
            and misses[-1] == index - 1
            and notes[index][0] - notes[index - 1][0] >= SPARSE_BEAT_MS
        ):
            return True
        misses.append(index)
        if len(misses) < SECTION_MISSES:
            continue
        if index - misses[0] < SECTION_NOTES:
            return True
        gaps = [notes[b][0] - notes[a][0] for a, b in pairwise(misses)]
        if max(gaps) - min(gaps) <= 4 * JITTER_MS:
            return True
    return False


def map_overlap(left: Chart, right: Chart) -> tuple[int, bool]:
    if left == right:
        return len(left), False
    pending = defaultdict(deque)
    for index, (_, lane) in enumerate(right):
        pending[lane].append(index)
    left_hits = bytearray(len(left))
    right_hits = bytearray(len(right))
    for index, (time_ms, lane) in enumerate(left):
        candidates = pending[lane]
        while candidates and right[candidates[0]][0] < time_ms - JITTER_MS:
            candidates.popleft()
        if candidates and right[candidates[0]][0] <= time_ms + JITTER_MS:
            left_hits[index] = right_hits[candidates.popleft()] = 1
    changed = _changed_section(left, left_hits) or _changed_section(right, right_hits)
    return left_hits.count(1), changed


def similar(left: Maps, right: Maps) -> bool:
    if left.keys() != right.keys():
        return False
    for map_id, notes in left.items():
        other = right[map_id]
        required = MIN_COVERAGE * max(len(notes), len(other))
        if 100 * min(len(notes), len(other)) < required:
            return False
        matches, changed = map_overlap(notes, other)
        if changed or 100 * matches < required:
            return False
    return True
