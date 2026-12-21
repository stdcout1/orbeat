extends TestCase


func test_empty_maps_and_missing_timing_are_quiet() -> void:
	for profile in [
		SongFingerprint.analyze({}, _timing(), 8000),
		SongFingerprint.analyze({"kick": null, "snare": ChartMap.new()}, _timing(), 8000),
		SongFingerprint.analyze({"bass": _chart([0])}, null, 8000),
		SongFingerprint.analyze({"bass": _chart([0])}, _timing(), 0),
	]:
		assert_eq(profile.trip, 0.0)
		assert_eq(profile.tone, 0.0)
		assert_eq(profile.intensity_at(-500.0), 0.0)
		assert_eq(profile.intensity_at(2000.0), 0.0)


func test_identity_ignores_track_order_and_names_with_pitch_and_strength_missing() -> void:
	var kick := _chart([0, 1000, 2000, 3000, 4000])
	var bass := _chart([500, 4500], 1500)
	var first := SongFingerprint.analyze({"kick": kick, "bass": bass}, _timing(), 8000)
	bass.id = "renamed"
	var second := SongFingerprint.analyze({"bass": bass, "kick": kick}, _timing(), 8000)
	assert_eq(first.seed_value, second.seed_value)
	assert_true(first.tone > 0.5 and first.tone < 1.0)
	assert_true(first.trip > 0.0 and first.trip <= 1.0)
	assert_eq(first.tone, second.tone)
	assert_eq(first.trip, second.trip)
	for ms in [-1000, 500, 2000, 6000, 8000]:
		assert_eq(first.intensity_at(ms), second.intensity_at(ms))
	bass.notes[0].pitch = 48.0
	var repitched := SongFingerprint.analyze({"kick": kick, "bass": bass}, _timing(), 8000)
	assert_true(repitched.seed_value != first.seed_value)


func test_varied_groove_changes_trip_at_equal_tempo_and_density() -> void:
	var loop := _chart([0, 1000, 2000, 3000, 4000, 5000, 6000, 7000])
	var shifted := _chart([0, 1000, 2250, 3250, 4000, 5000, 6250, 7250])
	var regular := SongFingerprint.analyze({"kick": loop}, _timing(), 8000)
	var varied := SongFingerprint.analyze({"kick": shifted}, _timing(), 8000)
	assert_true(varied.trip > regular.trip)
	assert_true(varied.seed_value != regular.seed_value)
	var faster := _chart([0, 500, 1125, 1625, 2000, 2500, 3125, 3625])
	var sped_up := SongFingerprint.analyze({"kick": faster}, _timing(250), 4000)
	assert_almost_eq(sped_up.trip, varied.trip)
	assert_almost_eq(sped_up.intensity_at(1000), varied.intensity_at(2000))


func test_hold_carries_energy_across_chapters_and_ends() -> void:
	var tap := SongFingerprint.analyze({"guitar": _chart([0])}, _timing(), 16000)
	var held := SongFingerprint.analyze({"guitar": _chart([0], 9000)}, _timing(), 16000)
	assert_true(held.seed_value != tap.seed_value)
	assert_true(held.trip > tap.trip)
	assert_true(held.intensity_at(6000) > held.intensity_at(10000))
	assert_true(held.intensity_at(10000) > 0.0)
	assert_eq(held.intensity_at(14000), 0.0)
	assert_eq(tap.intensity_at(6000), 0.0)


func test_same_tempo_different_contours_interpolate_and_seek() -> void:
	var early := SongFingerprint.analyze({"snare": _chart([0, 500, 1000])}, _timing(), 8000)
	var late := SongFingerprint.analyze({"snare": _chart([4000, 4500, 5000])}, _timing(), 8000)
	var peak := early.intensity_at(2000)
	assert_true(peak > late.intensity_at(2000))
	assert_true(early.intensity_at(6000) < late.intensity_at(6000))
	var between := early.intensity_at(4000)
	assert_true(between > 0.0 and between < peak)
	assert_almost_eq(early.intensity_at(3999), early.intensity_at(4001))
	assert_eq(early.intensity_at(NAN), 0.0)
	assert_eq(early.intensity_at(-10000), 0.0)
	assert_eq(early.intensity_at(2000), peak)


func test_dawnline_keeps_its_seed_and_rises_out_of_quiet_chapters() -> void:
	var package := M2mPackage.load("res://songs/dawnline/package") as M2mPackage
	if not package:
		fail("could not load Dawnline")
		return
	var tracks: Dictionary[String, ChartMap] = {}
	for piece in ["kick", "snare", "hihat", "ride", "cymbal"]:
		var entry := package.find_map("drums", "normal", piece, 1)
		tracks[piece] = package.load_map(entry.id) as ChartMap
	for part in ["guitar", "bass", "vocals"]:
		var entry := package.find_map(part, "normal")
		tracks[part] = package.load_map(entry.id) as ChartMap
	var profile := SongFingerprint.analyze(tracks, package.timing, package.duration_ms)
	assert_eq(profile.seed_value, 4_084_081_960)
	assert_true(profile.trip > 0.0 and profile.trip < 1.0)
	assert_true(profile.tone > 0.0 and profile.tone < 1.0)
	for ms in [34125, 74125, 114125, 130125]:
		assert_true(profile.intensity_at(ms) > 0.85, "peak at %d ms" % ms)
	for ms in [6125, 42125, 86125, 138125]:
		assert_true(profile.intensity_at(ms) < 0.5, "valley at %d ms" % ms)
	var previous := 0.0
	for ms in range(-2000, package.duration_ms, 16):
		var value := profile.intensity_at(ms)
		if not (value >= 0.0 and value <= 1.0 and absf(value - previous) < 0.01):
			fail("abrupt or invalid intensity at %d ms: %f to %f" % [ms, previous, value])
			return
		previous = value


func _chart(times: Array[int], duration_ms := 0) -> ChartMap:
	var chart := ChartMap.new()
	for time_ms in times:
		var note := ChartNote.new()
		note.time_ms = time_ms
		if duration_ms > 0:
			note.kind = ChartNote.Kind.HOLD
			note.end_time_ms = time_ms + duration_ms
		chart.notes.append(note)
	return chart


func _timing(beat_ms := 500) -> SongTiming:
	var anchors := [{"beat": [0, 0, 1], "sample": 0}, {"beat": [1, 0, 1], "sample": beat_ms * 48}]
	var doc := {
		"tempo": {"anchors": anchors, "time_signatures": []}, "beats": [], "timing_points": []
	}
	return SongTiming.parse(doc, 48000, "synthetic") as SongTiming
