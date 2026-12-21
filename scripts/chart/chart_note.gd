class_name ChartNote
extends RefCounted
## Times are the authored integer milliseconds. Only HOLD uses end_time_ms.

enum Kind { TAP, HOLD }

const NO_SAMPLE := -9_007_199_254_740_992


class Source:
	var map: String
	var event: String


var time_ms: int
var lane: int
var kind: Kind
var end_time_ms: int

## Core-only charts omit these. Exact beats are [whole, numerator, denominator].
var sample := NO_SAMPLE
var end_sample := NO_SAMPLE
var beat: PackedInt64Array
var end_beat: PackedInt64Array
var strength := NAN
var pitch := NAN
var piece: String
var part: String
var event: String
var source: Source
var end_kind: String
var release_window_ms: PackedInt64Array


static func parse(raw: Variant, at: String) -> RefCounted:
	if not raw is Dictionary or raw.get("type") not in ["tap", "hold"]:
		return ChartError.new("map", "note_type", at + ": expected a tap or hold")
	var note := ChartNote.new()
	note.kind = Kind.HOLD if raw.type == "hold" else Kind.TAP
	if note.kind == Kind.HOLD and raw.get("end_time_ms") == null:
		return ChartError.new("map", "hold_end", at + ": hold needs end_time_ms")
	for key in ["time_ms", "lane"]:
		if not M2mJson.is_integer(raw.get(key)):
			return ChartError.new("map", "integer", at + ": expected integer " + key)
	for key in ["end_time_ms", "sample", "end_sample"]:
		if raw.has(key) and not M2mJson.is_integer(raw[key]):
			return ChartError.new("map", "integer", at + ": expected integer " + key)
	note.time_ms = int(raw.time_ms)
	note.lane = int(raw.lane)
	note.end_time_ms = int(raw.get("end_time_ms", 0))
	note.sample = int(raw.get("sample", NO_SAMPLE))
	note.end_sample = int(raw.get("end_sample", NO_SAMPLE))
	var error := note._read_detail(raw, at)
	return error if error else note


func _read_detail(raw: Dictionary, at: String) -> ChartError:
	for key in ["beat", "end_beat"]:
		if raw.has(key) and not M2mJson.is_beat(raw[key]):
			return ChartError.new("map", "beat", at + ": noncanonical " + key)
	for key in ["piece", "part", "event", "end_kind"]:
		if raw.has(key) and not raw[key] is String:
			return ChartError.new("map", "format", at + ": expected string " + key)
	for key in ["strength", "pitch"]:
		if raw.has(key) and not M2mJson.is_number(raw[key]):
			return ChartError.new("map", "number", at + ": expected number " + key)
	if raw.has("from"):
		var link: Variant = raw.from
		if (
			not link is Dictionary
			or not link.get("map") is String
			or not link.get("event") is String
		):
			return ChartError.new("map", "link", at + ": expected from.map and from.event")
		source = Source.new()
		source.map = link.map
		source.event = link.event
	if raw.has("release_window_ms"):
		var window: Variant = raw.release_window_ms
		if not window is Array or window.size() != 2 or not window.all(M2mJson.is_integer):
			return ChartError.new("map", "integer", at + ": expected two release_window_ms values")
		release_window_ms = PackedInt64Array(window)
	beat = PackedInt64Array(raw.get("beat", []))
	end_beat = PackedInt64Array(raw.get("end_beat", []))
	strength = raw.get("strength", NAN)
	pitch = raw.get("pitch", NAN)
	piece = raw.get("piece", "")
	part = raw.get("part", "")
	event = raw.get("event", "")
	end_kind = raw.get("end_kind", "")
	return null
