extends TestCase

const DAWNLINE_DOWNBEAT := 6000

const FIXTURES := "res://tests/fixtures/m2m"
const DAWNLINE := "res://songs/dawnline/package"


func test_m2m_conformance() -> void:
	var root := ProjectSettings.globalize_path(FIXTURES)
	var suite: Variant = JSON.parse_string(
		FileAccess.get_file_as_string(root.path_join("conformance.json"))
	)
	if not suite is Dictionary or not suite.get("cases") is Array or suite.cases.is_empty():
		fail("missing m2m conformance cases")
		return
	var accepted := 0
	var rejected := 0
	var map_count := 0
	for case in suite.cases:
		var result := M2mPackage.load(root.path_join(case.package))
		match case.expect:
			"ok":
				if not result is M2mPackage:
					fail("%s: %s" % [case.id, result])
					continue
				_check_package(result, case)
				map_count += result.maps.size()
				accepted += 1
			"reject":
				_check_rejection(result, case)
				rejected += 1
			_:
				fail("unknown expectation: " + case.expect)
	assert_true(accepted > 0 and rejected > 0)
	assert_eq(accepted + rejected, suite.cases.size())
	print(
		(
			"  m2m cases: %d accepted packages, %d maps, %d rejections"
			% [accepted, map_count, rejected]
		)
	)


func test_dawnline_preserves_every_lane_and_sample_time() -> void:
	var package := M2mPackage.load(DAWNLINE) as M2mPackage
	if not package:
		fail("could not load Dawnline")
		return
	assert_eq(package.sample_rate, 48000)
	assert_eq(package.maps.size(), 12)
	assert_eq(package.check_links(), 3515)
	var notes := 0
	var holds := 0
	for entry in package.maps:
		var chart := package.load_map(entry.id) as ChartMap
		if not chart:
			fail("could not load " + entry.id)
			return
		var raw: Dictionary = JSON.parse_string(
			FileAccess.get_file_as_string(DAWNLINE.path_join(entry.file))
		)
		assert_eq(chart.id, raw.id, entry.id)
		assert_eq(chart.notes.size(), raw.notes.size(), entry.id)
		if not failures.is_empty():
			return
		for i in chart.notes.size():
			var at := "%s notes[%d]" % [entry.id, i]
			var note := chart.notes[i]
			var row: Dictionary = raw.notes[i]
			assert_eq(note.lane, row.lane, at)
			assert_eq(note.kind == ChartNote.Kind.HOLD, row.type == "hold", at)
			assert_eq(note.sample, row.sample, at)
			assert_eq(note.time_ms, row.time_ms, at)
			_check_dawnline_time(note.time_ms, row.sample, note.beat, at)
			notes += 1
			if row.type == "hold":
				assert_eq(note.end_sample, row.end_sample, at)
				assert_eq(note.end_time_ms, row.end_time_ms, at)
				_check_dawnline_time(note.end_time_ms, row.end_sample, note.end_beat, at + " end")
				holds += 1
			if not failures.is_empty():
				return
	assert_eq(notes, 5353)
	assert_eq(holds, 328)


func _check_dawnline_time(ms: int, sample: int, beat: PackedInt64Array, at: String) -> void:
	assert_eq((sample - DAWNLINE_DOWNBEAT) * beat[2], 24000 * (beat[0] * beat[2] + beat[1]), at)
	var error_samples := absi(ms * 48 - sample)
	assert_true(error_samples <= 24, at + ": more than half a millisecond off")
	if error_samples == 24:
		assert_eq(ms % 2, 0, at + ": half milliseconds round to even")


func _check_package(package: M2mPackage, case: Dictionary) -> void:
	assert_eq(package.maps.size(), case.maps.size(), case.id)
	assert_true(package.timing is SongTiming, "%s: %s" % [case.id, package.timing])
	assert_true(package.audio_path is String, "%s: %s" % [case.id, package.audio_path])
	for entry in package.maps:
		var label := "%s %s" % [case.id, entry.id]
		if not case.maps.has(entry.id):
			fail(label + ": unexpected map")
			continue
		var result := package.load_map(entry.id)
		if not result is ChartMap:
			fail("%s: %s" % [label, result])
			continue
		_check_map(result, entry, case.maps[entry.id], label)
	if case.has("links"):
		assert_eq(package.check_links(), case.links, case.id + " links")
	for part in case.get("pitch", {}):
		var lines := package.load_pitch(part)
		if not lines is ChartPitch:
			fail("%s %s pitch: %s" % [case.id, part, lines])
			continue
		var frames := 0
		for phrase in lines.phrases:
			frames += phrase.pitch.size()
		assert_eq(lines.phrases.size(), case.pitch[part].phrases, case.id)
		assert_eq(frames, case.pitch[part].frames, case.id)
	for part in case.get("sync", {}):
		var point := package.sync_point(part)
		assert_eq(point.reference, case.sync[part].reference, case.id + " " + part)
		assert_eq(point.bias_ms, case.sync[part].bias_ms, case.id + " " + part)


func _check_map(
	chart: ChartMap, entry: M2mPackage.MapSummary, expected: Dictionary, label: String
) -> void:
	assert_eq(chart.id, entry.id, label)
	assert_eq(chart.part, entry.part, label)
	assert_eq(chart.piece, entry.piece, label)
	assert_eq(chart.tier, entry.tier, label)
	assert_eq(chart.lane_count, entry.lane_count, label)
	assert_eq(chart.lane_count, expected.lane_count, label)
	assert_eq(chart.notes.size(), entry.notes, label)
	assert_eq(chart.notes.size(), expected.notes, label)
	var holds := 0
	var lines := PackedStringArray()
	for note in chart.notes:
		if note.kind == ChartNote.Kind.HOLD:
			holds += 1
			lines.append("%d %d hold %d\n" % [note.time_ms, note.lane, note.end_time_ms])
		else:
			lines.append("%d %d tap -\n" % [note.time_ms, note.lane])
	assert_eq(holds, entry.holds, label)
	assert_eq(holds, expected.holds, label)
	assert_eq("".join(lines).sha256_text(), expected.core_sha256, label)


func _check_rejection(result: RefCounted, case: Dictionary) -> void:
	var error: Variant = result
	if case.stage != "manifest":
		if not result is M2mPackage:
			fail("%s: manifest rejected early: %s" % [case.id, result])
			return
		match case.stage:
			"map":
				error = result.load_map(case.map)
			"pitch":
				error = result.load_pitch(case.part)
			"links":
				error = result.check_links()
			"audio":
				error = result.audio_path
			_:
				fail("unknown rejection stage: " + case.stage)
				return
	if not error is ChartError:
		fail("%s: expected %s/%s, got %s" % [case.id, case.stage, case.reason, error])
		return
	assert_eq(error.stage, case.stage, case.id)
	assert_eq(error.reason, case.reason, "%s: %s" % [case.id, error])
	assert_false(error.detail.is_empty(), case.id)
