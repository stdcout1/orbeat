class_name M2mPackage
extends RefCounted
## load() reads only manifest.json. Check for ChartError before using any load result.


class MapSummary:
	var id: String
	var part: String
	var piece: String
	var tier: String
	var level: float
	var lane_count: int
	var notes: int
	var holds: int
	var nps: float
	var time_basis: String
	var file: String
	var sha256: String

	func _init(row: Dictionary) -> void:
		id = row.id
		part = row.part
		piece = row.piece if row.get("piece") != null else ""
		tier = row.tier
		level = row.level
		lane_count = int(row.lane_count)
		notes = int(row.notes)
		holds = int(row.get("holds", 0))
		nps = row.get("nps", 0.0)
		time_basis = row.get("time_basis", "")
		file = row.file
		sha256 = row.get("sha256", "")


class SyncPoint:
	var reference: Variant
	var bias_ms: float

	static func parse(row: Variant) -> SyncPoint:
		if not row is Dictionary or not M2mJson.is_number(row.get("bias_ms", 0)):
			return null
		if row.get("reference") != null and not row.reference is String:
			return null
		var point := SyncPoint.new()
		point.reference = row.get("reference")
		point.bias_ms = row.get("bias_ms", 0.0)
		return point


var manifest: Dictionary
var title: String
var artist: String
var duration_ms: int
var sample_rate: int
var parts: PackedStringArray
var maps: Array[MapSummary] = []

## SongTiming or ChartError, loaded the first time the beat grid is requested.
var timing: RefCounted:
	get:
		if timing == null:
			var doc: Variant = _files.read_document("song", _song_file)
			timing = doc if doc is ChartError else SongTiming.parse(doc, sample_rate, _song_file)
		return timing

## The verified audio file, an empty string for --audio none, or a ChartError.
var audio_path: Variant:
	get:
		if audio_path == null:
			audio_path = (
				""
				if _audio_file.is_empty()
				else _files.verified_audio_path(_audio_file, _audio_sha256)
			)
		return audio_path

var _files: M2mFiles
var _audio_file: String
var _audio_sha256: String
var _song_file: String
var _by_id: Dictionary[String, MapSummary] = {}
var _default_sync: SyncPoint
var _per_part: Dictionary[String, SyncPoint] = {}
var _pitch: Dictionary[String, Dictionary] = {}


## Returns M2mPackage or ChartError. dir can be a filesystem or res:// package directory.
static func load(dir: String) -> RefCounted:
	var package := M2mPackage.new()
	package._files = M2mFiles.new(dir)
	var doc: Variant = package._files.read_document("manifest", "manifest.json")
	if doc is ChartError:
		return doc
	var error := package._read_manifest(doc)
	if error:
		return error
	doc.make_read_only()
	package.manifest = doc
	return package


## Returns ChartMap or ChartError. A refused map does not invalidate the others.
func load_map(id: String) -> RefCounted:
	var entry: MapSummary = _by_id.get(id)
	if not entry:
		return ChartError.new("map", "format", "manifest.json: no map " + id)
	var doc: Variant = _files.read_document("map", entry.file, entry.sha256)
	if doc is ChartError:
		return doc
	return ChartMap.parse(doc, entry.file)


## Returns ChartPitch or ChartError, or null if the part has no pitch document.
func load_pitch(part := "vocals") -> RefCounted:
	if not _pitch.has(part):
		return null
	var entry := _pitch[part]
	var doc: Variant = _files.read_document("pitch", entry.file, entry.get("sha256", ""))
	if doc is ChartError:
		return doc
	return ChartPitch.parse(doc, entry.file)


## Explicitly read every map to check derived notes. Returns the link count or ChartError.
func check_links() -> Variant:
	var charts: Dictionary[String, ChartMap] = {}
	var events: Dictionary[String, Dictionary] = {}
	for entry in maps:
		var result := load_map(entry.id)
		if result is ChartError:
			return result
		var chart: ChartMap = result
		charts[entry.id] = chart
		var index: Dictionary[String, ChartNote] = {}
		for note in chart.notes:
			if not note.event.is_empty():
				index[note.event] = null if index.has(note.event) else note
		events[entry.id] = index
	var count := 0
	for id in charts:
		var chart := charts[id]
		for i in chart.notes.size():
			var note := chart.notes[i]
			if not note.source:
				continue
			var target := note.source.map
			var at := "%s notes[%d]" % [_by_id[id].file, i]
			if id == target or not events.has(target):
				return ChartError.new("links", "link", at + ": invalid source map " + target)
			var source: ChartNote = events[target].get(note.source.event)
			if not source:
				return ChartError.new("links", "link", at + ": missing or ambiguous source event")
			if chart.time_basis == charts[target].time_basis:
				var both_samples := (
					source.sample != ChartNote.NO_SAMPLE and note.sample != ChartNote.NO_SAMPLE
				)
				if (
					note.time_ms != source.time_ms
					or (both_samples and note.sample != source.sample)
				):
					return ChartError.new("links", "link", at + ": time differs from source")
			count += 1
	return count


## Omit piece for a kit or whole instrument. A lane_count of zero accepts any layout.
func find_map(part: String, tier: String, piece := "", lane_count := 0) -> MapSummary:
	for entry in maps:
		if entry.part == part and entry.tier == tier and entry.piece == piece:
			if lane_count == 0 or entry.lane_count == lane_count:
				return entry
	return null


func available_tiers(part: String, piece := "") -> PackedStringArray:
	var tiers := PackedStringArray()
	for entry in maps:
		if entry.part == part and entry.piece == piece and entry.tier not in tiers:
			tiers.append(entry.tier)
	return tiers


func available_pieces(part := "drums") -> PackedStringArray:
	var pieces := PackedStringArray()
	for entry in maps:
		if entry.part == part and not entry.piece.is_empty() and entry.piece not in pieces:
			pieces.append(entry.piece)
	return pieces


func sync_point(part: String) -> SyncPoint:
	return _per_part.get(part, _default_sync)


func _read_manifest(doc: Dictionary) -> ChartError:
	if not doc.get("maps") is Array or not doc.get("timing") is Dictionary:
		return _invalid("format", "expected maps and timing")
	for key in ["parts", "files", "pitch", "stems"]:
		if not doc.get(key, []) is Array:
			return _invalid("format", "expected array " + key)
	var error := _read_song(doc)
	if not error:
		error = _read_parts(doc)
	if not error:
		error = _read_maps(doc.maps)
	if not error:
		error = _read_files(doc)
	if not error:
		error = _read_band(doc.get("band", {}))
	return error


func _read_song(doc: Dictionary) -> ChartError:
	var song: Variant = doc.get("song")
	var audio: Variant = doc.get("audio")
	if not song is Dictionary or not song.get("title") is String or not audio is Dictionary:
		return _invalid("format", "expected song.title and audio")
	if song.get("artist") != null and not song.artist is String:
		return _invalid("format", "expected string song.artist")
	if (
		not M2mJson.is_integer(song.get("duration_ms"))
		or not M2mJson.is_integer(audio.get("sample_rate"))
		or audio.sample_rate < 1
	):
		return _invalid("integer", "expected duration_ms and positive sample_rate")
	if (
		not M2mFiles.is_relative(doc.get("song_file", "song.json"))
		or (audio.get("file") != null and not M2mFiles.is_relative(audio.file))
	):
		return _invalid("path", "invalid song_file or audio.file")
	if audio.get("sha256") != null and not audio.sha256 is String:
		return _invalid("checksum", "invalid audio.sha256")
	title = song.title
	artist = song.artist if song.get("artist") != null else ""
	duration_ms = int(song.duration_ms)
	sample_rate = int(audio.sample_rate)
	_song_file = doc.get("song_file", "song.json")
	_audio_file = audio.file if audio.get("file") != null else ""
	_audio_sha256 = audio.sha256 if audio.get("sha256") != null else ""
	return null


func _read_parts(doc: Dictionary) -> ChartError:
	var convention: Dictionary = doc.timing
	_default_sync = SyncPoint.parse(
		{
			"reference": convention.get("sync_reference"),
			"bias_ms": convention.get("sync_bias_ms", 0)
		}
	)
	var overrides: Variant = convention.get("sync_per_part", {})
	if not _default_sync or not overrides is Dictionary:
		return _invalid("sync", "invalid timing block")
	for part in overrides:
		var point := SyncPoint.parse(overrides[part])
		if not point:
			return _invalid("sync", "invalid sync point for " + part)
		_per_part[part] = point
	for row in doc.get("parts", []):
		if not row is Dictionary or not row.get("id") is String:
			return _invalid("format", "expected part id")
		if row.get("stem") != null and not M2mFiles.is_relative(row.stem):
			return _invalid("path", "invalid stem for " + row.id)
		if row.has("sync"):
			var given := SyncPoint.parse(row.sync)
			var expected := sync_point(row.id)
			if (
				not given
				or given.reference != expected.reference
				or given.bias_ms != expected.bias_ms
			):
				return _invalid("sync", "sync point differs from timing for " + row.id)
		parts.append(row.id)
	return null


func _read_maps(rows: Array) -> ChartError:
	var seen_files := {}
	for row in rows:
		if not ChartMap.has_identity(row) or not row.get("file") is String:
			return _invalid("format", "invalid map summary")
		if _by_id.has(row.id) or seen_files.has(row.file):
			return _invalid("duplicate", "duplicate map id or file for " + row.id)
		if not M2mJson.is_integer(row.get("lane_count")) or row.lane_count < 1:
			return _invalid("lane", "invalid lane_count for " + row.id)
		if (
			not M2mJson.is_integer(row.get("notes"))
			or row.notes < 0
			or not M2mJson.is_integer(row.get("holds", 0))
			or row.get("holds", 0) < 0
		):
			return _invalid("integer", "invalid note counts for " + row.id)
		if not row.get("sha256", "") is String or not M2mJson.is_number(row.get("nps", 0)):
			return _invalid("format", "invalid sha256 or nps for " + row.id)
		var entry := MapSummary.new(row)
		maps.append(entry)
		_by_id[entry.id] = entry
		seen_files[entry.file] = true
		if entry.part not in parts:
			parts.append(entry.part)
	return null


func _read_files(doc: Dictionary) -> ChartError:
	for group in ["files", "pitch", "stems"]:
		for row in doc.get(group, []):
			if not row is Dictionary or not M2mFiles.is_relative(row.get("file")):
				return _invalid("path", "invalid file in " + group)
			if not row.get("sha256", "") is String:
				return _invalid("checksum", "invalid sha256 for " + row.file)
			if group == "files":
				if _files.checksums.has(row.file):
					return _invalid("duplicate", "duplicate files entry for " + row.file)
				if not row.has("sha256"):
					return _invalid("checksum", "missing sha256 for " + row.file)
				_files.checksums[row.file] = row.sha256
			elif group == "pitch":
				if not row.get("part") is String:
					return _invalid("format", "invalid part for " + row.file)
				_pitch[row.part] = row
	return null


func _read_band(band: Variant) -> ChartError:
	if not band is Dictionary or not band.get("slots", []) is Array:
		return _invalid("band", "invalid band slots")
	for slot in band.get("slots", []):
		if not slot is Dictionary or not slot.get("maps") is Array:
			return _invalid("band", "invalid slot maps")
		for id in slot.maps:
			if not id is String or not _by_id.has(id):
				return _invalid("band", "slot names unknown map " + str(id))
		for key in ["microphone", "stem"]:
			if slot.get(key) != null and not M2mFiles.is_relative(slot[key]):
				return _invalid("path", "invalid band slot " + key)
	return null


static func _invalid(reason: String, detail: String) -> ChartError:
	return ChartError.new("manifest", reason, "manifest.json: " + detail)
