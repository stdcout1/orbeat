extends TestCase

const SONG := "res://songs/dawnline"


func test_world_uses_only_instrument_tracks_and_accepts_missing_parts() -> void:
	var package := M2mPackage.load(SONG + "/package") as M2mPackage
	var tracks := SongWorld.load_tracks(package)
	assert_eq(tracks.size(), 8)
	var notes := 0
	var holds := 0
	for part in tracks:
		for note in tracks[part].notes:
			notes += 1
			if note.kind == ChartNote.Kind.HOLD:
				holds += 1
	assert_eq(notes, 1838)
	assert_eq(holds, 328)
	assert_true(SongWorld.load_tracks(M2mPackage.new()).is_empty())


func test_direction_and_preview_change_strength_without_changing_the_song() -> void:
	var package := M2mPackage.load(SONG + "/package") as M2mPackage
	var automatic := SongWorld.build(package, "res://tests", [])
	var directed := SongWorld.build(package, SONG, [])
	var quiet := SongWorld.build(package, SONG, ["--trip=0"])
	var wild := SongWorld.build(package, SONG, ["--trip=1"])
	assert_eq(automatic.peak_trip, automatic.fingerprint.trip)
	assert_almost_eq(directed.peak_trip, 0.78)
	assert_eq(wild.fingerprint.seed_value, directed.fingerprint.seed_value)
	assert_eq(quiet.fingerprint.seed_value, automatic.fingerprint.seed_value)
	for ms in [-1900, 6125, 62125, 138125]:
		assert_eq(quiet.trip_at(ms), 0.0)
		assert_true(directed.trip_at(ms) > automatic.trip_at(ms))
		assert_true(wild.trip_at(ms) > directed.trip_at(ms))
		assert_true(wild.trip_at(ms) <= 1.0)
	assert_true(wild.trip_at(62125) > wild.trip_at(6125))


func test_orbit_crossfades_to_fever_only_at_climaxes_even_after_a_seek() -> void:
	var package := M2mPackage.load(SONG + "/package") as M2mPackage
	var directed := SongWorld.build(package, SONG, [])
	var orbit := SongWorld.build(package, SONG, ["--trip=0.78"])
	var fever := SongWorld.build(package, SONG, ["--trip=1"])
	var quiet := SongWorld.build(package, SONG, ["--trip=0"])
	for ms in [24125, 34125, 40125, 133125, 64125, 74125, 24125]:
		assert_almost_eq(directed.trip_at(ms), fever.trip_at(ms))
		assert_true(orbit.trip_at(ms) < directed.trip_at(ms))
		assert_eq(quiet.trip_at(ms), 0.0)
	for ms in [18125, 44125, 80125 + 900, 104125 - 900, 142125]:
		assert_almost_eq(directed.trip_at(ms), orbit.trip_at(ms))
	for ms in [24125 - 450, 80125 + 450]:
		assert_almost_eq(directed.trip_at(ms), (orbit.trip_at(ms) + fever.trip_at(ms)) / 2.0)
	package.timing.sections.clear()
	var unmarked := SongWorld.build(package, SONG, [])
	assert_almost_eq(unmarked.trip_at(74125), orbit.trip_at(74125))
