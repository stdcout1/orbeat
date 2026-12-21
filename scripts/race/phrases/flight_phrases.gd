class_name FlightPhrases
extends RefCounted
## Chart-time steering phrases. The seed chooses the shoulder, never the crossings.

const GAP_MS := 2800
const MAX_GAP_MS := 8000
const WARNING_MS := 2100
const REACTION_MS := 250
const MIN_PULL_MS := (WARNING_MS - REACTION_MS) >> 1
const ORDERS := {
	"Surf": ["GTM", "TME", "TM", "GT", "TE", "T"],
	"Weave": ["SMH", "SM", "SH", "S"],
	"Settle": ["GHE", "HME", "MGE", "GE", "HE", "ME", "E"],
}
const KINDS := {
	"G": "glass", "T": "tide", "X": "exit", "M": "moons", "S": "stone", "H": "slit", "E": "eye"
}


class Mark:
	var family: String
	var kind: String
	var time_ms: int
	var side: float
	var height: float
	var release_ms: int
	var start_ms: int


class Phrase:
	var family: String
	var steps: String
	var times: PackedInt64Array


var _last_ms: int
var _times: Dictionary[String, PackedInt64Array] = {}
var _exits: Dictionary[int, int] = {}
var _releases: Dictionary[int, int] = {}
var _heights: Dictionary[int, float] = {}


static func build(
	world: SongWorld, timing: SongTiming, duration_ms: int
) -> Array[FlightPhrases.Mark]:
	var planner := FlightPhrases.new()
	planner._last_ms = duration_ms - 600
	planner._read_cues(world.tracks, timing)
	var phrases := planner._reserve()
	for length in [3, 2, 1]:
		for family: String in ORDERS:
			for order: String in ORDERS[family]:
				if order.length() == length:
					phrases = planner._fill(phrases, family, order)
	return planner._marks(phrases, world.fingerprint.seed_value if world.fingerprint else 0)


func _read_cues(tracks: Dictionary[String, ChartMap], timing: SongTiming) -> void:
	for key: String in KINDS:
		_times[key] = PackedInt64Array()
	var bars := PackedInt64Array()
	for beat in timing.downbeats:
		bars.append(beat.time_ms)
	bars.sort()
	_times["X"] = bars
	var bass := PackedInt64Array()
	if tracks.has("bass"):
		for note in tracks["bass"].notes:
			var ms := note.time_ms
			if note.strength >= 0.60:
				bass.append(ms)
			if note.kind != ChartNote.Kind.HOLD:
				continue
			var i := bars.bsearch(ms + GAP_MS)
			if i == bars.size() or note.end_time_ms < bars[i] - MIN_PULL_MS:
				continue
			_exits[ms] = bars[i]
			_releases[ms] = maxi(_releases.get(ms, 0), note.end_time_ms)
		_times["T"] = PackedInt64Array(_exits.keys())
	if tracks.has("kick"):
		for note in tracks["kick"].notes:
			var i := bass.bsearch(note.time_ms - 60)
			if note.strength >= 0.60 and i < bass.size() and bass[i] <= note.time_ms + 60:
				_times["M"].append(note.time_ms)
	if tracks.has("snare"):
		for note in tracks["snare"].notes:
			if note.strength >= 0.70:
				_times["S"].append(note.time_ms)
	if tracks.has("guitar"):
		var notes := tracks["guitar"].notes
		for i in range(1, notes.size()):
			if notes[i].time_ms == notes[i - 1].time_ms:
				_times["G"].append(notes[i].time_ms)
	if tracks.has("cymbal"):
		var cymbals := PackedInt64Array()
		for note in tracks["cymbal"].notes:
			cymbals.append(note.time_ms)
		for i in range(1, timing.sections.size()):
			var end := timing.sections[i].start_ms
			var bar := bars.bsearch(end) - 1
			var hit := cymbals.bsearch(end) - 1
			if bar >= 0 and hit >= 0 and cymbals[hit] >= bars[bar]:
				_times["H"].append(cymbals[hit])
		_times["H"].sort()
	if tracks.has("vocals"):
		_read_eyes(tracks["vocals"].notes)
	for key in _times:
		var times := _times[key]
		_times[key] = times.slice(times.bsearch(GAP_MS), times.bsearch(_last_ms, false))


func _read_eyes(notes: Array[ChartNote]) -> void:
	var pitches := PackedFloat64Array()
	for note in notes:
		if is_finite(note.pitch):
			pitches.append(note.pitch)
	pitches.sort()
	for note in notes:
		if note.kind != ChartNote.Kind.HOLD or note.end_time_ms <= note.time_ms:
			continue
		var height := 0.0
		if is_finite(note.pitch) and pitches.size() > 1:
			var first := pitches.bsearch(note.pitch)
			var last := pitches.bsearch(note.pitch, false) - 1
			height = float(first + last) / (pitches.size() - 1) - 1.0
		_heights[note.end_time_ms] = height
	_times["E"] = PackedInt64Array(_heights.keys())
	_times["E"].sort()


func _steps(order: String) -> String:
	return order.replace("T", "TX").replace("S", "SSS")


func _viable_onsets(order: String, limit_ms: int) -> Array[PackedInt64Array]:
	var steps := _steps(order)
	var layers: Array[PackedInt64Array] = [_times[steps[-1]]]
	for i in range(steps.length() - 2, -1, -1):
		var next := layers[0]
		if next.is_empty():
			return []
		var gap := limit_ms
		if steps[i] == "S" and steps[i + 1] == "S":
			gap = mini(4500, gap)
		var valid := PackedInt64Array()
		for ms in _times[steps[i]]:
			var j := next.bsearch(ms + GAP_MS)
			if j == next.size() or next[j] > ms + gap:
				continue
			if steps[i] == "T" and next[j] != _exits[ms]:
				continue
			valid.append(ms)
		layers.push_front(valid)
	return layers


func _first(
	family: String, order: String, paths: Array[PackedInt64Array], start_ms: int, end_ms: int
) -> Phrase:
	if paths.is_empty():
		return null
	var phrase := Phrase.new()
	phrase.family = family
	phrase.steps = _steps(order)
	for layer in paths:
		var i := layer.bsearch(start_ms)
		if i == layer.size() or layer[i] > end_ms:
			return null
		phrase.times.append(layer[i])
		start_ms = layer[i] + GAP_MS
	return phrase


func _tightest_phrase(family: String, start_ms: int, end_ms: int) -> Phrase:
	for order: String in ORDERS[family]:
		var low := GAP_MS
		var high := MAX_GAP_MS
		var best := _first(family, order, _viable_onsets(order, high), start_ms, end_ms)
		if not best:
			continue
		while low < high and best.times.size() > 1:
			var mid := (low + high) >> 1
			var pick := _first(family, order, _viable_onsets(order, mid), start_ms, end_ms)
			if pick:
				best = pick
				high = mid
			else:
				low = mid + 1
		return best
	return null


func _reserve() -> Array[Phrase]:
	var picks: Array[Phrase] = []
	var families := PackedStringArray()
	for family: String in ORDERS:
		var pick := _tightest_phrase(family, GAP_MS, _last_ms)
		if pick:
			picks.append(pick)
			families.append(family)
	picks.sort_custom(func(a: Phrase, b: Phrase) -> bool: return a.times[0] < b.times[0])
	for i in range(1, picks.size()):
		if picks[i].times[0] - picks[i - 1].times[-1] >= GAP_MS:
			continue
		picks = _cover_families(families, GAP_MS)
		for j in picks.size():
			var start := GAP_MS if j == 0 else picks[j - 1].times[-1] + GAP_MS
			var end := _last_ms if j + 1 == picks.size() else picks[j + 1].times[0] - GAP_MS
			picks[j] = _tightest_phrase(picks[j].family, start, end)
		break
	return picks


func _cover_families(families: PackedStringArray, start_ms: int) -> Array[Phrase]:
	var best: Array[Phrase] = []
	for i in families.size():
		var family := families[i]
		var order: String = ORDERS[family][-1]
		var first := _first(family, order, _viable_onsets(order, MAX_GAP_MS), start_ms, _last_ms)
		if not first:
			continue
		var remaining := families.duplicate()
		remaining.remove_at(i)
		var rest := _cover_families(remaining, first.times[-1] + GAP_MS)
		if rest.size() + 1 > best.size():
			rest.push_front(first)
			best = rest
			if best.size() == families.size():
				break
	return best


func _fill(picks: Array[Phrase], family: String, order: String) -> Array[Phrase]:
	var paths := _viable_onsets(order, MAX_GAP_MS)
	if paths.is_empty() or paths[0].is_empty():
		return picks
	var result: Array[Phrase] = []
	var start := GAP_MS
	for i in picks.size() + 1:
		var end := _last_ms if i == picks.size() else picks[i].times[0] - GAP_MS
		while start <= end:
			var next := _first(family, order, paths, start, end)
			if not next:
				break
			result.append(next)
			start = next.times[-1] + GAP_MS
		if i < picks.size():
			result.append(picks[i])
			start = picks[i].times[-1] + GAP_MS
	return result


func _marks(phrases: Array[Phrase], seed_value: int) -> Array[Mark]:
	var result: Array[Mark] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	for phrase in phrases:
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		for i in phrase.times.size():
			var mark := Mark.new()
			mark.family = phrase.family
			mark.kind = KINDS[phrase.steps[i]]
			mark.start_ms = phrase.times[0]
			mark.time_ms = phrase.times[i]
			mark.side = -side if mark.kind == "stone" and i == 1 else side
			if mark.kind == "tide":
				mark.release_ms = _releases[mark.time_ms]
			if mark.kind == "eye":
				mark.height = _heights[mark.time_ms]
			result.append(mark)
	return result
