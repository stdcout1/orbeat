class_name Updraft
extends RefCounted

const MIN_STEP_MS := 1800

var timing: SongTiming
var section: SongTiming.Section
var gates: Array[LightGate] = []


class LightGate:
	extends Crossing

	var axis: Vector2
	var half_width: float

	func _init(at_ms: int, direction: Vector2, offset: float, width: float) -> void:
		time_ms = at_ms
		kind = "glass"
		axis = direction.normalized()
		center = axis * offset
		half_width = width

	func clearance(xy: Vector2, _far_moon := false) -> float:
		return half_width - absf(axis.dot(xy - center)) - CORE


static func install(timing: SongTiming, duration_ms: int, wells: Array[Crossing]) -> Updraft:
	if timing.anchors.size() < 2:
		return null
	var span := _climb(timing)
	if not span or span.start_ms < 0 or span.end_ms > duration_ms:
		return null
	var bars := _crossings(timing, span)
	if bars.is_empty():
		return null
	var entrance: Crossing
	for well in wells:
		if well.time_ms >= span.end_ms:
			break
		if well.release_ms > span.start_ms:
			return null
		if well.time_ms < span.start_ms:
			continue
		if well.time_ms != span.start_ms or well.kind != "glass":
			return null
		entrance = well
	if entrance:
		wells.erase(entrance)
	var passage := Updraft.new()
	passage.timing = timing
	passage.section = span
	var width := 1.54 - 0.38 * span.intensity
	passage.gates.append(LightGate.new(bars[0], Vector2(1, 0.32), -2.1, width))
	passage.gates.append(LightGate.new(bars[1], Vector2(0, 1), 1.18, width * 0.79))
	passage.gates.append(LightGate.new(bars[2], Vector2(1, -0.32), 2.1, width))
	return passage


static func _climb(timing: SongTiming) -> SongTiming.Section:
	var peak := SongWorld.CLIMAX_INTENSITY
	var climb: SongTiming.Section
	for i in range(1, timing.sections.size()):
		var rising := timing.sections[i - 1]
		var next := timing.sections[i]
		if rising.end_ms > next.start_ms:
			return null
		if rising.end_ms != next.start_ms or rising.intensity >= SongWorld.CLIMAX_INTENSITY:
			continue
		if next.intensity >= peak:
			peak = next.intensity
			climb = rising
	return climb


static func _crossings(timing: SongTiming, span: SongTiming.Section) -> PackedInt64Array:
	var bars := PackedInt64Array()
	var previous: SongTiming.Beat
	for beat in timing.downbeats:
		if beat.time_ms < span.start_ms or beat.time_ms > span.end_ms:
			continue
		if absf(timing.ms_at_beat(beat.beat) - beat.time_ms) > 1.0:
			return []
		if previous and (beat.time_ms <= previous.time_ms or beat.bar != previous.bar + 1):
			return []
		bars.append(beat.time_ms)
		previous = beat
	if bars.size() < 5 or bars[0] != span.start_ms or bars[-1] != span.end_ms:
		return []
	var crossings := PackedInt64Array()
	var previous_ms := span.start_ms
	for quarter in range(1, 5):
		var ms := bars[roundi((bars.size() - 1) * quarter / 4.0)]
		var step := ms - previous_ms
		if step < MIN_STEP_MS or step > FlightPhrases.MAX_GAP_MS:
			return []
		if quarter < 4:
			crossings.append(ms)
		previous_ms = ms
	return crossings


func approaching(ms: float) -> LightGate:
	for gate in gates:
		if gate.time_ms >= ms:
			return gate
	return null


func sample(ms: float, xy: Vector2, reading: Dictionary) -> void:
	var gate := approaching(ms - RaceCourse.CROSSING_MS)
	if not gate or gate.time_ms > ms + RaceCourse.CROSSING_MS:
		return
	var margin := gate.clearance(xy)
	if margin <= 0.000001:
		reading.contact_id = gate.time_ms
	elif margin <= RaceCourse.SKIM_CLEARANCE:
		reading.skim_id = gate.time_ms
