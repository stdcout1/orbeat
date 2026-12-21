extends TestCase

const FIXTURES := "res://tests/fixtures/m2m/"


func test_selects_kit_piece_and_instrument_by_metadata() -> void:
	var package := _load_fixture("song_34/package")
	if not package:
		return
	assert_eq(package.parts, PackedStringArray(["full", "drums", "bass"]))
	assert_eq(package.available_pieces(), PackedStringArray(["kick", "snare", "hihat"]))
	assert_eq(
		package.available_tiers("drums", "kick"),
		PackedStringArray(["easy", "normal", "hard", "expert"])
	)
	assert_eq(package.find_map("drums", "expert").id, "drums.expert")
	assert_eq(package.find_map("drums", "expert", "kick", 1).id, "drums.kick.expert")
	assert_eq(package.find_map("full", "expert", "", 1).id, "full.expert")
	assert_eq(package.find_map("bass", "normal", "", 4).id, "bass.normal")
	assert_eq(package.find_map("drums", "expert", "", 4), null)
	assert_eq(package.find_map("drums", "expert", "cowbell"), null)
	var keys := _load_fixture("keys/package")
	if keys:
		assert_eq(keys.find_map("full", "expert", "", 4).id, "full.expert")


func test_exposes_typed_manifest_and_full_detail() -> void:
	var package := _load_fixture("example/package")
	if not package:
		return
	assert_eq(package.title, "m2m-chart example")
	assert_eq(package.artist, "")
	assert_eq(package.duration_ms, 28800)
	assert_eq(package.sample_rate, 44100)
	assert_eq(package.audio_path, "")
	var entry := package.find_map("full", "hard")
	assert_eq(entry.level, 7.5)
	assert_almost_eq(entry.nps, 2.1)
	var result := package.load_map(entry.id)
	assert_true(result is ChartMap, str(result))
	if not result is ChartMap:
		return
	var chart: ChartMap = result
	assert_eq(chart.time_basis, "grid")
	assert_eq(chart.lane_names, PackedStringArray(["full"]))
	assert_eq(chart.notes[0].piece, "kick")
	assert_eq(chart.notes[2].beat, PackedInt64Array([1, 1, 2]))
	var hold := chart.notes[5]
	assert_eq(hold.kind, ChartNote.Kind.HOLD)
	assert_eq(hold.time_ms, 2018)
	assert_eq(hold.end_time_ms, 2818)
	assert_eq(hold.sample, 88992)
	assert_eq(hold.end_sample, 124272)
	assert_eq(hold.end_beat, PackedInt64Array([6, 0, 1]))
	assert_eq(hold.release_window_ms, PackedInt64Array([100, 100]))
	assert_eq(hold.pitch, 64.0)
	assert_eq(hold.strength, 0.75)
	assert_eq(hold.part, "vocals")
	assert_eq(hold.event, "e0006")


func test_refusal_is_local_to_the_map() -> void:
	var package := _load_fixture("cases/bad_checksum")
	if not package:
		return
	var error := package.load_map("full.hard") as ChartError
	assert_true(error != null)
	if error:
		assert_eq(error.stage, "map")
		assert_eq(error.reason, "checksum")
	assert_true(package.load_map("full.easy") is ChartMap)
	assert_true(package.load_map("missing") is ChartError)


func test_audio_uses_files_checksum_if_not_in_audio_block() -> void:
	var dir := DirAccess.create_temp("orbeat-chart")
	var root := dir.get_current_dir()
	var manifest: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string(
			ProjectSettings.globalize_path(FIXTURES + "example/package/manifest.json")
		)
	)
	manifest.audio.file = "audio.wav"
	manifest.files.append({"file": "audio.wav", "sha256": "bytes".sha256_text()})
	_write(root.path_join("manifest.json"), JSON.stringify(manifest))
	_write(root.path_join("audio.wav"), "bytes")
	var package := M2mPackage.load(root) as M2mPackage
	assert_true(package != null)
	if package:
		assert_eq(package.audio_path, root.path_join("audio.wav"))
	_write(root.path_join("audio.wav"), "damaged")
	package = M2mPackage.load(root) as M2mPackage
	assert_true(package != null)
	if package:
		assert_true(package.audio_path is ChartError)


func _load_fixture(path: String) -> M2mPackage:
	var result := M2mPackage.load(ProjectSettings.globalize_path(FIXTURES + path))
	assert_true(result is M2mPackage, path + ": " + str(result))
	return result as M2mPackage


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
