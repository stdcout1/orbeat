class_name RaceRhythm
extends RefCounted

const APPROACH_MS := 1650
const EXIT_MS := 250
const MAIN_TOLERANCE := 0.125

var times := PackedInt64Array()
var accents: Dictionary[int, bool] = {}


func _init(chart: ChartMap, timing: SongTiming, course: RaceCourse, practice := false) -> void:
	var groups := ChartShards.race_times(chart)
	if not practice and chart.tier not in ["easy", "normal"]:
		times = groups
		return
	_pick_beats(groups, timing, MAIN_TOLERANCE)
	if accents.is_empty():
		_pick_beats(groups, timing, 0.5)
	for at in groups:
		if accents.has(at) or (not practice and not _steering(course, at)):
			times.append(at)


func _pick_beats(groups: PackedInt64Array, timing: SongTiming, tolerance: float) -> void:
	var previous := -INF
	var best := -1
	var gap := INF
	for at in groups:
		var beat := timing.beat_at_ms(at)
		var whole := roundf(beat)
		var offset := absf(beat - whole)
		if offset > tolerance:
			continue
		if whole == previous:
			if offset >= gap:
				continue
			accents.erase(best)
		previous = whole
		gap = offset
		best = at
		accents[at] = true


func _steering(course: RaceCourse, at: int) -> bool:
	var next := course.approaching(at - EXIT_MS)
	return next != null and next.time_ms <= at + APPROACH_MS
