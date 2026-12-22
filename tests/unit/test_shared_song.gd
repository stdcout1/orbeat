extends TestCase

const NORMAL := "full.normal"
const HARD := "full.hard"
const SECOND := "maps/full.hard.json"

var _host := SongLibrary.new()
var _guest := SongLibrary.new()
var _course: SongLibrary.Course
var _zip: String


func before_each() -> void:
	var id := Crypto.new().generate_random_bytes(8).hex_encode()
	_host._root = "user://host-" + id
	_guest._root = "user://guest-" + id
	_zip = "user://fixture-" + id + ".zip"
	var files := _files()
	files["audio.wav.import"] = "private metadata".to_ascii_buffer()
	files["preview.html"] = "private preview".to_ascii_buffer()
	var entry := _host._import_bytes(_pack(files))
	if not entry:
		fail(_host.last_error)
		return
	_course = _host.load_course(entry.package_dir, NORMAL)
	assert_true(_course != null, _host.last_error)


func after_each() -> void:
	for library in [_host, _guest]:
		if DirAccess.dir_exists_absolute(library._root):
			for name in DirAccess.get_directories_at(library._root):
				SongLibrary._discard(library._root.path_join(name))
			assert_eq(DirAccess.remove_absolute(library._root), OK)
		library.free()
	assert_eq(DirAccess.remove_absolute(_zip), OK)


func test_shared_song_round_trip_returns_selected_playable_course_and_reuses_cache() -> void:
	var bytes := _host.share(_course)
	assert_false(bytes.is_empty(), _host.last_error)
	assert_true(bytes.size() < 16000, "The silent WAV should compress.")
	_assert_cache(_host, [_course.digest])
	_save(_zip, bytes)
	var reader := ZIPReader.new()
	assert_eq(reader.open(_zip), OK)
	var paths := reader.get_files()
	paths.sort()
	var expected := PackedStringArray(_files().keys())
	expected.append("maps/")
	expected.sort()
	assert_eq(paths, expected)
	reader.close()
	var digest := FileAccess.get_sha256(_course.package_dir.path_join("manifest.json"))
	var info := _host.offer(_course, bytes)
	assert_eq(
		info,
		{
			"title": "Synthetic song",
			"digest": digest,
			"duration_ms": 1000,
			"map_id": NORMAL,
			"key": ("race3:" + digest + ":" + NORMAL).sha256_text(),
			"size": bytes.size(),
			"sha256": FileAccess.get_sha256(_zip),
		}
	)
	info = JSON.parse_string(JSON.stringify(info))
	assert_eq(_guest.locate(info), null)
	assert_false(_guest.last_error.is_empty())
	var received := _guest.accept_shared(bytes, info)
	if not received:
		fail(_guest.last_error)
		return
	assert_eq(received.package_dir, _guest._root.path_join(digest))
	assert_true(FileAccess.file_exists(received.package.audio_path))
	assert_eq(received.chart.id, NORMAL)
	assert_eq(received.stream.get_length(), 1.0)
	assert_true(received.package.load_map(HARD) is ChartMap)
	assert_eq(_guest.last_error, "")
	assert_eq(_guest.locate(info).chart.id, NORMAL)
	assert_eq(_guest.accept_shared(bytes, info).key, _course.key)
	_assert_cache(_guest, [digest])
	var local := _host.offer(_course, PackedByteArray())
	assert_eq(local.size, 0)
	assert_eq(local.sha256, "")
	assert_eq(_guest.locate(local).key, _course.key)
	assert_eq(_guest.accept_shared(bytes, local), null)
	_save(received.package_dir.path_join(SECOND), "changed".to_ascii_buffer())
	assert_eq(_guest.locate(info), null)
	assert_eq(_guest.accept_shared(bytes, info), null)
	_assert_cache(_guest, [digest])


func test_switching_difficulty_reuses_only_verified_audio_not_charts_or_shared_files() -> void:
	var hard := _host.load_course(_course.package_dir, HARD, _course)
	assert_eq(hard.stream, _course.stream)
	assert_eq(hard.chart.id, HARD)
	assert_eq(_course.chart.id, NORMAL)
	assert_true(hard.key != _course.key)
	_save(_course.package_dir.path_join(SECOND), "changed".to_ascii_buffer())
	assert_eq(_host.load_course(_course.package_dir, HARD, _course), null)
	assert_true(_host.share(hard).is_empty())


func test_shared_song_offer_mismatches_never_publish_or_leave_pending_files() -> void:
	var bytes := _host.share(_course)
	var info := _host.offer(_course, bytes)
	for changes in [
		{"title": "Different song"},
		{"title": "a\u007fb"},
		{"duration_ms": 1001},
		{"duration_ms": 1000.1},
		{"size": str(bytes.size())},
		{"key": false},
		{"key": "0".repeat(64)},
		{"map_id": HARD},
		{"digest": "../../outside"},
		{"digest": "a".repeat(64), "key": ("race3:" + "a".repeat(64) + ":" + NORMAL).sha256_text()},
		{"map_id": "full.easy", "key": ("race3:" + info.digest + ":full.easy").sha256_text()},
		{"extra": true},
	]:
		var bad := info.merged(changes, true)
		assert_true(_host.locate(bad) == null, str(changes))
		_reject(bytes, bad)
	_reject(bytes, info.merged({"size": bytes.size() + 1}, true))
	_reject(bytes, info.merged({"sha256": "0".repeat(64)}, true))
	bytes[10] ^= 1
	_reject(bytes, info)


func test_shared_song_validates_even_unselected_maps_and_rejects_bad_archives() -> void:
	var files := _files()
	files[SECOND][0] = 0
	var bytes := _pack(files)
	_reject(bytes, _host.offer(_course, bytes))
	for bad in [_pack(_files(), true), bytes.slice(0, -1), "invalid".to_ascii_buffer()]:
		_reject(bad, _host.offer(_course, bad))
	var invalid := _files(true)
	bytes = _pack(invalid)
	var info := _host.offer(_course, bytes)
	info.digest = _hash(invalid["manifest.json"])
	info.key = ("race3:" + info.digest + ":" + NORMAL).sha256_text()
	_reject(bytes, info)
	assert_true("timing" in _guest.last_error, _guest.last_error)


func test_shared_song_refuses_builtin_unknown_inconsistent_and_extra_files() -> void:
	var dir := _course.package_dir
	_course.package_dir = SongLibrary.BUILTIN
	assert_true(_host.offer(_course, PackedByteArray([1])).is_empty())
	assert_eq(_host.offer(_course, PackedByteArray()).size, 0)
	_refused()
	_course.package_dir = _guest._root.path_join(_course.digest)
	_refused()
	_course.package_dir = dir
	_course.title = "Wrong song"
	_refused()
	_course.title = "Synthetic song"
	for name in ["audio.wav.import", "preview.html", ".hidden", "maps/extra.json"]:
		var path := dir.path_join(name)
		_save(path, "not shared".to_ascii_buffer())
		_refused()
		assert_eq(DirAccess.remove_absolute(path), OK)
	var subdir := dir.path_join("maps/private")
	assert_eq(DirAccess.make_dir_absolute(subdir), OK)
	_refused()
	assert_eq(DirAccess.remove_absolute(subdir), OK)
	_save(dir.path_join(SECOND), "changed".to_ascii_buffer())
	_refused()


func test_shared_song_rejects_symlinked_cache_files_and_publish_destination() -> void:
	if OS.has_feature("web") or OS.has_feature("windows"):
		return
	var dir := _course.package_dir
	var user := DirAccess.open("user://")
	var bytes := _host.share(_course)
	var info := _host.offer(_course, bytes)
	assert_eq(DirAccess.make_dir_absolute(_guest._root), OK)
	var target := _guest._root.path_join(info.digest)
	assert_eq(user.create_link(ProjectSettings.globalize_path(dir), target), OK)
	assert_eq(_guest.locate(info), null)
	assert_eq(_guest.accept_shared(bytes, info), null)
	assert_eq(DirAccess.remove_absolute(target), OK)
	for name in ["maps", SECOND, "audio.wav", "manifest.json"]:
		var path := dir.path_join(name)
		var moved := _guest._root.path_join(name.get_file())
		assert_eq(DirAccess.rename_absolute(path, moved), OK)
		assert_eq(user.create_link(ProjectSettings.globalize_path(moved), path), OK)
		_refused()
		assert_eq(DirAccess.remove_absolute(path), OK)
		assert_eq(DirAccess.rename_absolute(moved, path), OK)
	assert_false(_host.share(_course).is_empty(), _host.last_error)


func _refused() -> void:
	assert_true(_host.share(_course).is_empty())
	assert_false(_host.last_error.is_empty())
	_assert_cache(_host, [_course.digest])


func _reject(bytes: PackedByteArray, info: Dictionary) -> void:
	assert_eq(_guest.accept_shared(bytes, info), null)
	assert_false(_guest.last_error.is_empty())
	if DirAccess.dir_exists_absolute(_guest._root):
		_assert_cache(_guest, [])


func _assert_cache(library: SongLibrary, expected: Array) -> void:
	var root := DirAccess.open(library._root)
	root.include_hidden = true
	assert_eq(root.get_directories(), PackedStringArray(expected))
	assert_true(root.get_files().is_empty())


func _save(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	assert_true(file.store_buffer(bytes))
	file.close()


func _pack(files: Dictionary, duplicate := false) -> PackedByteArray:
	var archive := ZIPPacker.new()
	assert_eq(archive.open(_zip), OK)
	var paths := files.keys()
	if duplicate:
		paths.append("manifest.json")
	for path in paths:
		assert_eq(archive.start_file(path), OK)
		assert_eq(archive.write_file(files[path]), OK)
		assert_eq(archive.close_file(), OK)
	assert_eq(archive.close(), OK)
	return FileAccess.get_file_as_bytes(_zip)


func _second_of_silence() -> PackedByteArray:
	var wav := (
		("52494646a43e000057415645666d74201000000001000100401f0000803e00000200100064617461803e0000")
		. hex_decode()
	)
	wav.resize(44 + 8000 * 2)
	return wav


func _files(bad_timing := false) -> Dictionary:
	var wav := _second_of_silence()
	var song := {
		"document": "song",
		"beats": [],
		"timing_points": [],
		"tempo":
		{
			"time_signatures": [],
			"anchors": [{"beat": [0, 0, 1], "sample": 0}, {"beat": [1, 0, 1], "sample": 4000}]
		}
	}
	var files := {"audio.wav": wav, "song.json": _json(song)}
	var maps := []
	for id in [NORMAL, HARD]:
		var summary := {
			"id": id,
			"part": "full",
			"tier": id.get_extension(),
			"file": "maps/" + id + ".json",
			"lane_count": 4,
			"level": 3,
			"notes": 1
		}
		maps.append(summary)
		var map := summary.duplicate()
		map.document = "map"
		map.lanes = {"count": 4, "scheme": "keys"}
		map.notes = [
			{"type": "tap", "time_ms": 2000 if bad_timing and id == HARD else 100, "lane": 1}
		]
		files[summary.file] = _json(map)
	var rows := []
	for path in files:
		rows.append({"file": path, "sha256": _hash(files[path])})
	files["manifest.json"] = _json(
		{
			"document": "manifest",
			"song": {"title": "Synthetic song", "duration_ms": 1000},
			"audio": {"file": "audio.wav", "sample_rate": 8000},
			"timing": {},
			"maps": maps,
			"files": rows
		}
	)
	return files


func _json(doc: Dictionary) -> PackedByteArray:
	doc.format = "m2m-beatmap"
	doc.format_version = "1.2.0"
	return JSON.stringify(doc).to_utf8_buffer()


func _hash(bytes: PackedByteArray) -> String:
	var hash := HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return hash.finish().hex_encode()
