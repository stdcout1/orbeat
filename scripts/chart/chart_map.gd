class_name ChartMap
extends RefCounted
## Lane numbers and equal-time notes retain the map's order.

const MAX_NOTES := 1_000_000

var id: String
var part: String
var piece: String
var tier: String
var level: float
var lane_count: int
var lane_scheme: String
var lane_names: PackedStringArray
var time_basis: String
var notes: Array[ChartNote] = []


static func has_identity(row: Variant) -> bool:
	return (
		row is Dictionary
		and row.get("id") is String
		and row.get("part") is String
		and row.get("tier") is String
		and (row.get("piece") == null or row.piece is String)
		and M2mJson.is_number(row.get("level"))
		and (not row.has("time_basis") or row.time_basis in ["grid", "measured"])
	)


static func parse(doc: Dictionary, file: String) -> RefCounted:
	if not has_identity(doc) or not doc.get("notes") is Array:
		return ChartError.new("map", "format", file + ": invalid map metadata or notes")
	if doc.notes.size() > MAX_NOTES:
		return ChartError.new("map", "limit", file + ": more than 1000000 notes")
	var chart := ChartMap.new()
	chart.id = doc.id
	chart.part = doc.part
	chart.piece = doc.piece if doc.get("piece") != null else ""
	chart.tier = doc.tier
	chart.level = doc.level
	chart.time_basis = doc.get("time_basis", "")
	var error := chart._read_lanes(doc.get("lanes"), file)
	if error:
		return error
	for i in doc.notes.size():
		var at := "%s notes[%d]" % [file, i]
		var result := ChartNote.parse(doc.notes[i], at)
		if result is ChartError:
			return result
		var note: ChartNote = result
		if note.lane < 0 or note.lane >= chart.lane_count:
			return ChartError.new("map", "lane", at + ": lane out of range")
		if i > 0 and note.time_ms < chart.notes[-1].time_ms:
			return ChartError.new("map", "order", at + ": time_ms decreases")
		chart.notes.append(note)
	return chart


func _read_lanes(lanes: Variant, file: String) -> ChartError:
	if not lanes is Dictionary or not M2mJson.is_integer(lanes.get("count")):
		return ChartError.new("map", "integer", file + ": expected integer lanes.count")
	if lanes.count < 1:
		return ChartError.new("map", "lane", file + ": no lanes")
	if not lanes.get("scheme") is String or not lanes.get("names", []) is Array:
		return ChartError.new("map", "format", file + ": invalid lane scheme or names")
	lane_count = int(lanes.count)
	lane_scheme = lanes.scheme
	for name in lanes.get("names", []):
		if name != null and not name is String:
			return ChartError.new("map", "format", file + ": invalid lane name")
		lane_names.append(name if name != null else "")
	return null
