class_name ChartShards
extends RefCounted

const LANES_PER_PLAYER := 4
const CORRIDORS := [
	Vector3(0, 3.6, -4.4),
	Vector3(-7.5, 4.2, -8.7),
	Vector3(-5.2, -0.75, -4.5),
	Vector3(-4.9, -4.8, -8.1),
	Vector3(5.3, 4.9, -8.4),
	Vector3(5.2, 0.5, -4.6),
	Vector3(6.8, -4.6, -8.9),
	Vector3(-0.3, -3.7, -4.5),
]
const SWING_MS := [175, 135, -155, -115, 150, -175, -135, 155, 115, -150]


## ChartMap orders rows by onset. Holds and taps share one press at the same ms.
static func solo_times(chart: ChartMap, min_gap_ms := 1) -> PackedInt64Array:
	var times := PackedInt64Array()
	for note in chart.notes:
		if times.is_empty() or note.time_ms - times[-1] >= min_gap_ms:
			times.append(note.time_ms)
	return times


## One button cannot distinguish overlapping perfect windows. Keep the first onset.
static func race_times(chart: ChartMap) -> PackedInt64Array:
	return solo_times(chart, 2 * RaceFlight.PERFECT_MS + 1)


static func rows(chart: ChartMap) -> Array:
	var out := []
	for note in chart.notes:
		var kind := ShardField.Kind.SMASH if note.part == "drums" else ShardField.Kind.SLICE
		out.append([note.time_ms, note.lane, kind])
		out.append([note.time_ms, note.lane + chart.lane_count, kind])
	return out


static func flights(rows: Array, targets: PackedVector3Array) -> Array[ShardField.Flight]:
	var out: Array[ShardField.Flight] = []
	for i in rows.size():
		var lane: int = rows[i][1]
		var left := lane < LANES_PER_PLAYER
		var pair := i >> 1
		var swing: float = SWING_MS[pair % SWING_MS.size()] * (1 if left else -1)
		var phase := (pair * 5 + lane * 2) % 13 / 12.0
		var offset: Vector3 = CORRIDORS[lane].rotated(Vector3.BACK, lerpf(-0.05, 0.05, phase))
		var start := targets[lane] + offset * (1.0 + swing / 2600.0)
		var hue := lerpf(0.86, 0.98, phase) if left else lerpf(0.21, 0.38, phase)
		out.append(ShardField.Flight.new(start, 1800.0 + swing, hue))
	return out
