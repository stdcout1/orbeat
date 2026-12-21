class_name SongTiming
extends RefCounted
## Interpolate between the exact sample anchors, not the rounded beat-line times.
## The first and last segments also apply outside the anchor range.


class Anchor:
	var beat: PackedInt64Array
	var sample: int


class Beat:
	var time_ms: int
	var sample: int
	var beat: int
	var bar: int
	var beat_in_bar: int


class Section:
	var start_ms: int
	var end_ms: int
	var intensity: float
	var label: String


var sections: Array[Section] = []
var anchors: Array[Anchor] = []
var beats: Array[Beat] = []
var downbeats: Array[Beat] = []
var _anchor_beats: PackedFloat64Array
var _anchor_ms: PackedFloat64Array


func beat_at_ms(ms: float) -> float:
	return _interpolate(ms, _anchor_ms, _anchor_beats)


func ms_at_beat(beat: float) -> float:
	return _interpolate(beat, _anchor_beats, _anchor_ms)


static func _interpolate(value: float, x: PackedFloat64Array, y: PackedFloat64Array) -> float:
	var i := clampi(x.bsearch(value) - 1, 0, x.size() - 2)
	return remap(value, x[i], x[i + 1], y[i], y[i + 1])


static func parse(doc: Dictionary, sample_rate: int, file: String) -> RefCounted:
	var tempo: Variant = doc.get("tempo")
	if not tempo is Dictionary or not tempo.get("anchors") is Array or tempo.anchors.size() < 2:
		return ChartError.new("song", "beat", file + ": expected at least two tempo anchors")
	if (
		not tempo.get("time_signatures") is Array
		or not doc.get("timing_points") is Array
		or not doc.get("beats") is Array
	):
		return ChartError.new("song", "format", file + ": invalid timing arrays")
	var timing := SongTiming.new()
	var error := timing._read_anchors(tempo.anchors, sample_rate, file)
	if not error:
		error = timing._read_beats(doc.beats, file)
	if error:
		return error
	if doc.get("sections") is Array:
		timing._read_sections(doc.sections)
	return timing


func _read_sections(rows: Array) -> void:
	for row: Variant in rows:
		if not row is Dictionary or not M2mJson.is_number(row.get("intensity")):
			continue
		if not M2mJson.is_integer(row.get("start_ms")) or not M2mJson.is_integer(row.get("end_ms")):
			continue
		if row.end_ms <= row.start_ms or row.intensity < 0.0 or row.intensity > 1.0:
			continue
		var section := Section.new()
		section.start_ms = int(row.start_ms)
		section.end_ms = int(row.end_ms)
		section.intensity = row.intensity
		section.label = row.label if row.get("label") is String else ""
		sections.append(section)


func _read_anchors(rows: Array, sample_rate: int, file: String) -> ChartError:
	for i in rows.size():
		var row: Variant = rows[i]
		var at := "%s tempo.anchors[%d]" % [file, i]
		if not row is Dictionary or not M2mJson.is_beat(row.get("beat")):
			return ChartError.new("song", "beat", at + ": expected a canonical beat")
		if not M2mJson.is_integer(row.get("sample")):
			return ChartError.new("song", "integer", at + ": expected integer sample")
		var anchor := Anchor.new()
		anchor.beat = PackedInt64Array(row.beat)
		anchor.sample = int(row.sample)
		var beat := anchor.beat[0] + float(anchor.beat[1]) / anchor.beat[2]
		var ms := anchor.sample * 1000.0 / sample_rate
		if i > 0 and (beat <= _anchor_beats[-1] or ms <= _anchor_ms[-1]):
			return ChartError.new(
				"song", "order", at + ": anchors must increase in beat and sample"
			)
		anchors.append(anchor)
		_anchor_beats.append(beat)
		_anchor_ms.append(ms)
	return null


func _read_beats(rows: Array, file: String) -> ChartError:
	for i in rows.size():
		var row: Variant = rows[i]
		var at := "%s beats[%d]" % [file, i]
		if not row is Dictionary:
			return ChartError.new("song", "format", at + ": expected an object")
		for key in ["beat", "bar", "beat_in_bar", "time_ms"]:
			if not M2mJson.is_integer(row.get(key)):
				return ChartError.new("song", "integer", at + ": expected integer " + key)
		if row.has("sample") and not M2mJson.is_integer(row.sample):
			return ChartError.new("song", "integer", at + ": expected integer sample")
		var line := Beat.new()
		line.time_ms = int(row.time_ms)
		line.sample = int(row.get("sample", ChartNote.NO_SAMPLE))
		line.beat = int(row.beat)
		line.bar = int(row.bar)
		line.beat_in_bar = int(row.beat_in_bar)
		beats.append(line)
		if line.beat_in_bar == 0:
			downbeats.append(line)
	return null
