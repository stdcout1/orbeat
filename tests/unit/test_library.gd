extends TestCase

const BUILTIN := SongLibrary.BUILTIN
const NORMAL := "maps/full.normal.json"
const TIERS := ["full.easy", "full.normal", "full.hard", "full.expert"]

var _library := SongLibrary.new()
var _zip: String


func before_each() -> void:
	_library._root = "user://library-test-" + Crypto.new().generate_random_bytes(8).hex_encode()
	_zip = _library._root + ".zip"


func after_each() -> void:
	if DirAccess.dir_exists_absolute(_library._root):
		for name in DirAccess.get_directories_at(_library._root):
			SongLibrary._discard(_library._root.path_join(name))
		DirAccess.remove_absolute(_library._root)
	if FileAccess.file_exists(_zip):
		DirAccess.remove_absolute(_zip)
	_library.free()


func test_library_real_package_raw_and_remapped_courses_match() -> void:
	var builtin := _library.list_songs()[0]
	assert_eq(builtin.title, "Dawnline")
	assert_eq(builtin.map_ids, PackedStringArray(TIERS))
	var archive := ZIPPacker.new()
	assert_eq(archive.open(_zip), OK)
	archive.compression_level = 0
	var manifest: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string(BUILTIN + "/manifest.json")
	)
	_add(archive, "package/preview.html", "<title>Preview</title>".to_utf8_buffer())
	var paths := PackedStringArray(["manifest.json", "audio.wav.import"])
	for row in manifest.files:
		paths.append(row.file)
	for path in paths:
		_add(archive, "package/" + path, FileAccess.get_file_as_bytes(BUILTIN.path_join(path)))
	assert_eq(archive.close(), OK)
	var entry := _library.import_zip(_zip)
	if not entry:
		fail(_library.last_error)
		return
	assert_eq(entry.map_ids, builtin.map_ids)
	assert_eq(
		DirAccess.get_files_at(entry.package_dir),
		PackedStringArray(["audio.wav", "manifest.json", "song.json"])
	)
	var restarted := SongLibrary.new()
	restarted._root = _library._root
	var entries := restarted.list_songs()
	restarted.free()
	assert_eq(entries.size(), 2)
	assert_eq(entries[1].package_dir, entry.package_dir)
	var keys := {}
	for id in builtin.map_ids:
		var course := _library.load_course(BUILTIN, id)
		assert_true(course != null, _library.last_error)
		assert_eq(course.chart.id, id)
		if id == "full.normal":
			assert_eq(_hash(course.stream.data), manifest.audio.pcm_sha256)
		assert_eq(course.key.length(), 64)
		keys[id] = course.key
	assert_eq(keys.values().count(keys["full.normal"]), 1)
	var imported := _library.load_course(entry.package_dir, "full.normal")
	assert_true(imported.package.timing is SongTiming)
	assert_eq(imported.chart.notes.size(), 714)
	assert_eq(imported.stream.format, AudioStreamWAV.FORMAT_16_BITS)
	assert_eq(_hash(imported.stream.data), manifest.audio.pcm_sha256)
	assert_eq(imported.key, keys["full.normal"])
	assert_eq(_library.load_course(entry.package_dir, "drums.kick.normal"), null)
	assert_eq(_library.load_course(entry.package_dir + "/..", "full.normal"), null)


func test_library_course_key_binds_verified_audio_and_reimport_is_idempotent() -> void:
	var files := _files()
	_pack(files)
	var entry := _library.import_zip(_zip)
	if not entry:
		fail(_library.last_error)
		return
	var course := _library.load_course(entry.package_dir, "full.normal")
	assert_eq(_library.import_zip(_zip).package_dir, entry.package_dir)
	assert_eq(_library.list_songs().size(), 2)
	files["audio.wav"][45] = 17
	_pack(files)
	var second := _library.import_zip(_zip)
	var changed := _library.load_course(second.package_dir, "full.normal")
	assert_true(changed.key != course.key)
	var wav := FileAccess.open(entry.package_dir + "/audio.wav", FileAccess.WRITE)
	wav.store_buffer(files["audio.wav"])
	wav.close()
	assert_eq(_library.load_course(entry.package_dir, "full.normal"), null)
	assert_true("checksum" in _library.last_error, _library.last_error)


func test_library_native_picker_reports_selection_error_and_cancel() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(_library)
	var events: Array[String] = []
	_library.imported.connect(func(entry: SongLibrary.Entry) -> void: events.append(entry.title))
	_library.import_failed.connect(func(reason: String) -> void: events.append(reason))
	_library.import_canceled.connect(func() -> void: events.append("canceled"))
	_library.pick_import()
	var dialog := _library.get_child(0) as FileDialog
	assert_eq(dialog.access, FileDialog.ACCESS_FILESYSTEM)
	dialog.file_selected.emit(_zip)
	assert_false(_library.last_error.is_empty())
	assert_eq(events[0], _library.last_error)
	_pack(_files())
	dialog.file_selected.emit(_zip)
	dialog.canceled.emit()
	assert_eq(events.slice(1), ["Test song", "canceled"])


func test_library_rejects_unsafe_paths_and_non_data_files_without_publishing() -> void:
	for path in [
		"../escape.json",
		"maps/..\\escape.json",
		"world.cfg",
		"bad.gd",
		"bad.tres",
		"maps/aux.json",
		"maps/other.json"
	]:
		var files := _files()
		files[path] = "unsafe".to_ascii_buffer()
		_pack(files)
		_rejected()


func test_library_rejects_truncation_and_huge_declared_sizes_before_inflate() -> void:
	_pack(_files())
	var bytes := FileAccess.get_file_as_bytes(_zip)
	assert_eq(_library._import_bytes(bytes.slice(0, -1)), null)
	var central := bytes.decode_u32(bytes.size() - 6)
	var local := bytes.decode_u32(central + 42)
	bytes.encode_u32(central + 24, 0x7fffffff)
	bytes.encode_u32(local + 22, 0x7fffffff)
	assert_eq(_library._import_bytes(bytes), null)
	assert_true("MiB" in _library.last_error, _library.last_error)


func test_library_rejects_invalid_untrusted_documents() -> void:
	for bad in ["{", '{"format":1,"format":2}', "[".repeat(70) + "]".repeat(70)]:
		var files := _files()
		files["manifest.json"] = bad.to_ascii_buffer()
		_pack(files)
		_rejected()
	var files := _files()
	var manifest: Dictionary = JSON.parse_string(_manifest(files).get_string_from_utf8())
	manifest.audio.channels = {"bad": true}
	files["manifest.json"] = _json(manifest)
	_pack(files)
	_rejected("channels")
	files = _files()
	var doc: Dictionary = JSON.parse_string(files[NORMAL].get_string_from_utf8())
	doc.notes[0].time_ms = 2000
	files[NORMAL] = _json(doc)
	_pack(files)
	_rejected("timing")
	files = _files()
	var song: Dictionary = JSON.parse_string(files["song.json"].get_string_from_utf8())
	song.tempo.anchors[1].sample = 1
	files["song.json"] = _json(song)
	_pack(files)
	_rejected("tempo")


func test_last_sample_can_round_to_song_duration_but_not_lie_outside_the_wav() -> void:
	for sample in [48000, 48001, ChartNote.NO_SAMPLE, 47996]:
		var files := _files()
		var doc: Dictionary = JSON.parse_string(files[NORMAL].get_string_from_utf8())
		doc.notes[0].time_ms = 1000
		if sample != ChartNote.NO_SAMPLE:
			doc.notes[0].sample = sample
		files[NORMAL] = _json(doc)
		var manifest: Dictionary = JSON.parse_string(_manifest(files).get_string_from_utf8())
		manifest.audio.num_samples = 48000
		files["manifest.json"] = _json(manifest)
		_pack(files)
		if sample != 47996:
			_rejected("timing")
			continue
		var entry := _library.import_zip(_zip)
		assert_true(entry != null, _library.last_error)
		if entry:
			var selection := _library.load_course(entry.package_dir, "full.normal")
			assert_eq(selection.chart.notes[0].sample, 47996)
			assert_eq(selection.chart.notes[0].time_ms, 1000)


func test_library_rejects_bad_wav_and_manifest_checksums() -> void:
	var files := _files()
	files["audio.wav"][0] = 0
	_pack(files)
	_rejected("WAV")
	files = _files()
	files["manifest.json"] = (
		_manifest(files)
		. get_string_from_utf8()
		. replace(_hash(files[NORMAL]), "0".repeat(64))
		. to_utf8_buffer()
	)
	_pack(files)
	_rejected("checksum")


func _rejected(reason := "") -> void:
	assert_eq(_library.import_zip(_zip), null)
	assert_false(_library.last_error.is_empty())
	if not reason.is_empty():
		assert_true(reason in _library.last_error, _library.last_error)
	assert_true(DirAccess.get_directories_at(_library._root).is_empty())


func _pack(files: Dictionary) -> void:
	var archive := ZIPPacker.new()
	assert_eq(archive.open(_zip), OK)
	if not files.has("manifest.json"):
		_add(archive, "manifest.json", _manifest(files))
	for path in files:
		_add(archive, path, files[path])
	assert_eq(archive.close(), OK)


func _add(archive: ZIPPacker, path: String, data: PackedByteArray) -> void:
	assert_eq(archive.start_file(path), OK)
	assert_eq(archive.write_file(data), OK)
	assert_eq(archive.close_file(), OK)


func _files() -> Dictionary:
	var wav := FileAccess.open(BUILTIN + "/audio.wav", FileAccess.READ).get_buffer(44 + 192000)
	wav.encode_u32(4, wav.size() - 8)
	wav.encode_u32(40, wav.size() - 44)
	var song := {
		"document": "song",
		"beats": [],
		"timing_points": [],
		"tempo":
		{
			"time_signatures": [],
			"anchors": [{"beat": [0, 0, 1], "sample": 0}, {"beat": [1, 0, 1], "sample": 24000}]
		}
	}
	var map := _summary()
	map.document = "map"
	map.lanes = {"count": 4, "scheme": "keys"}
	map.notes = [{"type": "tap", "time_ms": 100, "lane": 1}]
	return {"audio.wav": wav, "song.json": _json(song), NORMAL: _json(map)}


func _summary() -> Dictionary:
	return {
		"id": "full.normal",
		"part": "full",
		"tier": "normal",
		"file": NORMAL,
		"lane_count": 4,
		"level": 3,
		"notes": 1
	}


func _manifest(files: Dictionary) -> PackedByteArray:
	var rows := []
	for path in ["audio.wav", "song.json", NORMAL]:
		rows.append({"file": path, "sha256": _hash(files[path])})
	return _json(
		{
			"document": "manifest",
			"song": {"title": "Test song", "duration_ms": 1000},
			"audio": {"file": "audio.wav", "sample_rate": 48000},
			"timing": {},
			"maps": [_summary()],
			"files": rows
		}
	)


func _json(doc: Dictionary) -> PackedByteArray:
	doc.format = "m2m-beatmap"
	doc.format_version = "1.2.0"
	return JSON.stringify(doc).to_utf8_buffer()


func _hash(bytes: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return hash.finish().hex_encode()
