class_name LibraryPackage
extends RefCounted
## Orbeat's playable subset of m2m. The manifest digest commits to every data file,
## including the source WAV even when the shipped pack contains a Godot remap instead.

const BUILTIN := "res://songs/dawnline/package"
const MAX_NOTES := 10000
const MAX_DURATION_MS := 600000

static var _id := RegEx.create_from_string(r"^[a-z0-9][a-z0-9_.-]{0,79}\z")
static var _sha := RegEx.create_from_string(r"^[0-9a-f]{64}\z")

var package: M2mPackage
var digest: String
var map_ids: PackedStringArray
var stream: AudioStream
var chart: ChartMap

var _dir: String
var _audio: Dictionary


func read(dir: String) -> String:
	_dir = dir
	var manifest := dir.path_join("manifest.json")
	if not _file_ok("manifest.json", LibraryZip.MAX_JSON):
		return "Missing or oversized manifest.json."
	var result := M2mPackage.load(dir)
	if result is ChartError:
		return str(result)
	package = result
	digest = FileAccess.get_sha256(manifest)
	var doc := package.manifest
	_audio = doc.audio
	for field in ["duration_ms", "channels", "num_samples"]:
		if _audio.has(field) and not M2mJson.is_integer(_audio[field]):
			return "Invalid audio." + field
	if (
		package.title.strip_edges().is_empty()
		or package.title.length() > 160
		or package.title != package.title.strip_escapes()
		or package.duration_ms < 1
		or package.duration_ms > MAX_DURATION_MS
		or package.sample_rate < 8000
		or package.sample_rate > 96000
		or doc.get("song_file", "song.json") != "song.json"
		or _audio.get("file") != "audio.wav"
		or not _audio.get("encoding", "wav") is String
		or not doc.get("pitch", []).is_empty()
		or not doc.get("stems", []).is_empty()
	):
		return "Expected a titled m2m WAV package (up to 10 minutes), without pitch files or stems."
	return _check_files(doc.get("files", []))


func _check_files(files: Array) -> String:
	var sums: Dictionary[String, String] = {}
	for row in files:
		if not _sha.search(row.sha256):
			return "Expected SHA-256 for each file."
		sums[row.file] = row.sha256
	if (
		not sums.has("audio.wav")
		or not sums.has("song.json")
		or sums.size() != package.maps.size() + 2
		or _audio.get("sha256", sums["audio.wav"]) != sums["audio.wav"]
		or not _file_ok("song.json", LibraryZip.MAX_JSON)
	):
		return "Expected song.json, audio.wav and map checksums in files."
	if _dir != BUILTIN:
		var folder := DirAccess.open(_dir)
		if (
			not _file_ok("audio.wav", LibraryZip.MAX_AUDIO)
			or folder.is_link("maps")
			or not folder.dir_exists("maps")
			or DirAccess.get_files_at(_dir.path_join("maps")).size() != package.maps.size()
		):
			return "Missing WAV or unexpected map files."
	var notes := 0
	for entry in package.maps:
		notes += entry.notes
		if (
			not _id.search(entry.id)
			or not LibraryZip.map_path.search(entry.file)
			or not sums.has(entry.file)
			or (not entry.sha256.is_empty() and entry.sha256 != sums[entry.file])
			or not _file_ok(entry.file, LibraryZip.MAX_JSON)
			or entry.lane_count > 32
			or entry.notes > MAX_NOTES
			or notes > 60000
		):
			return "Invalid map path, checksum, lane or note count: " + entry.id.left(80)
		if (
			entry.part == "full"
			and entry.piece == ""
			and entry.tier in ["easy", "normal", "hard", "expert"]
			and entry.id == "full." + entry.tier
			and entry.lane_count == ChartShards.LANES_PER_PLAYER
			and entry.notes > 0
		):
			map_ids.append(entry.id)
	return "" if not map_ids.is_empty() else "No playable four-lane full.* maps."


func _file_ok(name: String, limit: int) -> bool:
	var size := FileAccess.get_size(_dir.path_join(name))
	return (
		size > 0 and size <= limit and (_dir == BUILTIN or not DirAccess.open(_dir).is_link(name))
	)


func validate(selection := "", check_all := false) -> String:
	var error := validate_charts(selection, check_all)
	return _load_audio() if error.is_empty() else error


func validate_charts(selection: String, check_all := false) -> String:
	if not selection.is_empty() and selection not in map_ids:
		return "That difficulty is not playable."
	if package.timing is ChartError:
		return str(package.timing)
	if not _valid_timing(package.timing):
		return "Invalid beat grid or unsafe tempo in song.json."
	for entry in package.maps:
		if not check_all and not selection.is_empty() and entry.id != selection:
			continue
		var result := package.load_map(entry.id)
		if result is ChartError:
			return str(result)
		if not _valid_chart(result, entry):
			return "Map disagrees with its summary or has invalid note timing: " + entry.id
		if entry.id == selection:
			chart = result
	return ""


func _valid_timing(timing: SongTiming) -> bool:
	var previous_ms := -1.0
	var previous_beat := 0.0
	for anchor in timing.anchors:
		var ms := anchor.sample * 1000.0 / package.sample_rate
		var beat := anchor.beat[0] + float(anchor.beat[1]) / anchor.beat[2]
		if ms < 0 or ms > package.duration_ms + 1 or absf(beat) > 100000:
			return false
		if previous_ms >= 0:
			var bpm := (beat - previous_beat) * 60000.0 / (ms - previous_ms)
			if bpm < 10.0 or bpm > 600.0:
				return false
		previous_ms = ms
		previous_beat = beat
	previous_ms = -1
	for line in timing.beats:
		if line.time_ms <= previous_ms or not _valid_time(line.time_ms, line.sample):
			return false
		previous_ms = line.time_ms
	return true


func _valid_chart(map: ChartMap, entry: M2mPackage.MapSummary) -> bool:
	if (
		map.id != entry.id
		or map.part != entry.part
		or map.tier != entry.tier
		or map.piece != entry.piece
		or map.lane_count != entry.lane_count
		or map.notes.size() != entry.notes
		or map.level != entry.level
		or map.time_basis != entry.time_basis
	):
		return false
	var holds := 0
	var lanes := {}
	for i in map.notes.size():
		var note := map.notes[i]
		if not _valid_onset(note):
			return false
		if i >= 64 and note.time_ms - map.notes[i - 64].time_ms < 1000:
			return false
		if entry.id in map_ids and note.time_ms <= lanes.get(note.lane, -1):
			return false
		if note.kind == ChartNote.Kind.HOLD:
			if (
				note.end_time_ms <= note.time_ms
				or not _valid_time(note.end_time_ms, note.end_sample)
			):
				return false
			holds += 1
		lanes[note.lane] = note.end_time_ms if note.kind == ChartNote.Kind.HOLD else note.time_ms
	return holds == entry.holds


func _valid_onset(note: ChartNote) -> bool:
	if not _valid_time(note.time_ms, note.sample):
		return false
	if note.sample != ChartNote.NO_SAMPLE and _audio.has("num_samples"):
		return note.sample < _audio.num_samples
	return note.time_ms < package.duration_ms


func _valid_time(ms: int, sample: int) -> bool:
	return (
		ms >= 0
		and ms <= package.duration_ms
		and (
			sample == ChartNote.NO_SAMPLE
			or (sample >= 0 and absf(ms - sample * 1000.0 / package.sample_rate) <= 0.501)
		)
	)


func _load_audio() -> String:
	if _dir == BUILTIN and OS.has_feature("web") and ResourceLoader.exists(BUILTIN + "/audio.ogg"):
		stream = (
			ResourceLoader.load(BUILTIN + "/audio.ogg", "AudioStreamOggVorbis")
			as AudioStreamOggVorbis
		)
	elif _dir == BUILTIN:
		# In a PCK the WAV only exists as a remapped AudioStreamWAV (.sample).
		stream = ResourceLoader.load(BUILTIN + "/audio.wav", "AudioStreamWAV") as AudioStreamWAV
	else:
		var path: Variant = package.audio_path
		if path is ChartError:
			return str(path)
		stream = _pcm(FileAccess.get_file_as_bytes(path))
	if (
		not stream
		or (stream is AudioStreamWAV and stream.mix_rate != package.sample_rate)
		or absf(stream.get_length() * 1000 - package.duration_ms) > 1.0
		or _audio.get("duration_ms", package.duration_ms) != package.duration_ms
		or _audio.get("encoding", "wav") != "wav"
	):
		return "Expected nonempty 16-bit PCM WAV matching the manifest rate, channels and duration."
	return ""


func _pcm(bytes: PackedByteArray) -> AudioStreamWAV:
	if (
		bytes.size() <= 44
		or bytes.slice(0, 4) != "RIFF".to_ascii_buffer()
		or bytes.decode_u32(4) != bytes.size() - 8
		or bytes.slice(8, 16) != "WAVEfmt ".to_ascii_buffer()
		or bytes.decode_u32(16) != 16
		or bytes.decode_u16(20) != 1
		or bytes.decode_u16(34) != 16
		or bytes.slice(36, 40) != "data".to_ascii_buffer()
	):
		return null
	var channels := bytes.decode_u16(22)
	var size := bytes.size() - 44
	if (
		channels not in [1, 2]
		or _audio.get("channels", channels) != channels
		or bytes.decode_u32(24) != package.sample_rate
		or bytes.decode_u32(28) != package.sample_rate * channels * 2
		or bytes.decode_u16(32) != channels * 2
		or bytes.decode_u32(40) != size
		or size % (channels * 2) != 0
		or _audio.get("num_samples", size / (channels * 2.0)) != size / (channels * 2.0)
	):
		return null
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.stereo = channels == 2
	wav.mix_rate = package.sample_rate
	wav.data = bytes.slice(44)
	return wav
