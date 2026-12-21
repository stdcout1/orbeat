extends TestCase

var world := SongWorld.new()
var timing := SongTiming.new()


func test_dawnline_reserves_each_preferred_passage_then_fills_other_gaps() -> void:
	var package := M2mPackage.load("res://songs/dawnline/package") as M2mPackage
	world = SongWorld.build(package, "", [])
	timing = package.timing
	var marks := FlightPhrases.build(world, timing, package.duration_ms)
	var replay := FlightPhrases.build(world, timing, package.duration_ms)
	var groups := {}
	var previous := 0
	var start := 0
	for i in marks.size():
		var mark := marks[i]
		assert_true(mark.time_ms - previous >= 2800)
		assert_true(mark.time_ms <= package.duration_ms - 600)
		assert_eq(mark.time_ms, replay[i].time_ms)
		assert_eq(mark.side, replay[i].side)
		assert_eq(absf(mark.side), 1.0)
		if mark.time_ms == mark.start_ms:
			start = mark.time_ms
			groups[start] = [mark.family]
		assert_eq(mark.start_ms, start)
		assert_eq(mark.family, groups[start][0])
		groups[start].append(mark.time_ms)
		if mark.kind != "tide":
			assert_eq(mark.release_ms, 0)
		if mark.time_ms == 16125:
			assert_eq(mark.release_ms, 19625)
		if mark.time_ms == 67012:
			assert_almost_eq(mark.height, 0.9928571429)
		previous = mark.time_ms
	assert_true(groups.size() > 3)
	assert_eq(groups.get(12125), ["Surf", 12125, 16125, 20125, 23125])
	assert_eq(groups.get(26625), ["Weave", 26625, 29625, 32625, 35875, 39125])
	assert_eq(groups.get(60125), ["Settle", 60125, 63625, 67012])


func test_long_surf_keeps_bass_release_and_pairs_the_kick_within_sixty_ms() -> void:
	_grid(120, 4)
	_note("bass", 4000, 8200)
	_note("bass", 12060, 0, 0.60)
	_note("kick", 12000, 0, 0.60)
	var marks := FlightPhrases.build(world, timing, 20000)
	assert_eq(_times(marks), [4000, 8000, 12000])
	assert_eq(_kinds(marks), ["tide", "exit", "moons"])
	assert_eq(marks[0].release_ms, 8200)
	world.tracks["kick"].notes[0].strength = 0.59
	assert_eq(_times(FlightPhrases.build(world, timing, 20000)), [4000, 8000])
	world.tracks["kick"].notes[0].strength = 0.60
	world.tracks["bass"].notes[1].time_ms += 1
	assert_eq(_times(FlightPhrases.build(world, timing, 20000)), [4000, 8000])


func test_tide_requires_half_the_post_reaction_window_and_the_first_eligible_bar() -> void:
	_grid(120, 4)
	_note("bass", 4000, 7074)
	assert_true(FlightPhrases.build(world, timing, 20000).is_empty())
	_note("bass", 4000, 7075)
	_note("bass", 16001)
	_note("kick", 16001)
	var marks := FlightPhrases.build(world, timing, 20000)
	assert_eq(_times(marks), [4000, 8000])
	assert_eq(marks[0].release_ms, 7075)


func test_three_four_uses_authored_downbeats_and_last_cymbal_before_the_section() -> void:
	_grid(180, 3, 16000)
	_note("bass", 3801, 7300)
	assert_eq(_times(FlightPhrases.build(world, timing, 20000)), [3801, 7000])
	world.tracks.clear()
	for ms in [3000, 6000, 9000]:
		_note("snare", ms, 0, 0.70)
	_note("kick", 12000)
	_note("bass", 12006)
	for ms in [14999, 15000, 15100, 16000]:
		_note("cymbal", ms)
	var marks := FlightPhrases.build(world, timing, 20000)
	assert_eq(_times(marks), [3000, 6000, 9000, 12000, 15100])
	assert_eq(_kinds(marks), ["stone", "stone", "stone", "moons", "slit"])
	assert_eq(marks[0].side, -marks[1].side)
	assert_eq(marks[2].side, marks[0].side)
	world.tracks["snare"].notes[1].strength = 0.699
	assert_true(FlightPhrases.build(world, timing, 20000).is_empty())


func test_fingerprint_can_mirror_the_weave_but_cannot_move_a_cue() -> void:
	for ms in [3001, 6042, 9007]:
		_note("snare", ms)
	world.fingerprint = SongFingerprint.new()
	var shoulders := {}
	for seed_value in 16:
		world.fingerprint.seed_value = seed_value
		var marks := FlightPhrases.build(world, timing, 20000)
		assert_eq(_times(marks), [3001, 6042, 9007])
		shoulders[marks[0].side] = true
	assert_true(shoulders.has(-1.0) and shoulders.has(1.0))


func test_minimise_longest_gap_before_breaking_ties_by_chart_time() -> void:
	for ms in [3000, 5800, 6200, 9400, 12600]:
		_note("snare", ms)
	assert_eq(_times(FlightPhrases.build(world, timing, 20000)), [3000, 6200, 9400])


func test_stones_obey_internal_gaps_and_both_song_buffers() -> void:
	for ms in [2800, 5600, 10100]:
		_note("snare", ms)
	assert_eq(_times(FlightPhrases.build(world, timing, 10700)), [2800, 5600, 10100])
	assert_true(FlightPhrases.build(world, timing, 10699).is_empty())
	var notes := world.tracks["snare"].notes
	notes[0].time_ms -= 1
	assert_true(FlightPhrases.build(world, timing, 20000).is_empty())
	notes[0].time_ms = 2801
	assert_true(FlightPhrases.build(world, timing, 20000).is_empty())
	notes[0].time_ms = 2800
	notes[2].time_ms += 1
	assert_true(FlightPhrases.build(world, timing, 20000).is_empty())


func test_unpitched_release_centres_the_eye_after_a_chord_and_slit() -> void:
	_grid(90, 4, 8000)
	_note("guitar", 4000)
	_note("guitar", 4000)
	_note("cymbal", 7530)
	_note("vocals", 7000, 11400)
	var marks := FlightPhrases.build(world, timing, 20000)
	assert_eq(_times(marks), [4000, 7530, 11400])
	assert_eq(_kinds(marks), ["glass", "slit", "eye"])
	assert_eq(marks[2].height, 0.0)
	world.tracks["guitar"].notes[1].time_ms += 1
	assert_eq(_times(FlightPhrases.build(world, timing, 20000)), [7530, 11400])


func test_voice_only_uses_tied_pitch_ranks_across_all_notes_but_only_marks_releases() -> void:
	_note("vocals", 1000, 0, 0.76, 60.0)
	_note("vocals", 2000, 3000, 0.76, 60.0)
	_note("vocals", 4000, 6000, 0.76, 63.0)
	_note("vocals", 7000, 9000, 0.76, 72.0)
	_note("vocals", 10000, 12000)
	var marks := FlightPhrases.build(world, timing, 20000)
	assert_eq(_times(marks), [3000, 6000, 9000, 12000])
	assert_eq(_kinds(marks), ["eye", "eye", "eye", "eye"])
	assert_almost_eq(marks[0].height, -2.0 / 3.0)
	assert_almost_eq(marks[1].height, 1.0 / 3.0)
	assert_eq(marks[2].height, 1.0)
	assert_eq(marks[3].height, 0.0)
	world.tracks["full"] = world.tracks["vocals"]
	world.tracks.erase("vocals")
	assert_true(FlightPhrases.build(world, timing, 20000).is_empty())


func test_conflicting_preferred_passages_leave_room_for_each_family() -> void:
	_grid(120, 4)
	for ms in [3000, 6000, 9000]:
		_note("snare", ms)
	_note("guitar", 3000)
	_note("guitar", 3000)
	_note("bass", 6000, 10000)
	_note("bass", 12000, 16000)
	_note("bass", 13000)
	_note("kick", 13000)
	_note("vocals", 17000, 19000)
	var marks := FlightPhrases.build(world, timing, 20000)
	assert_eq(_times(marks), [3000, 6000, 9000, 12000, 16000, 19000])
	assert_eq(_kinds(marks), ["stone", "stone", "stone", "tide", "exit", "eye"])
	assert_eq([marks[0].family, marks[3].family, marks[5].family], ["Weave", "Surf", "Settle"])


func test_dense_snares_produce_one_whole_group_in_a_ten_second_window() -> void:
	for ms in range(2800, 12800):
		_note("snare", ms)
	assert_eq(_times(FlightPhrases.build(world, timing, 13400)), [2800, 5600, 8400])


func _note(part: String, ms: int, end_ms := 0, strength := 0.76, pitch := NAN) -> void:
	if not world.tracks.has(part):
		world.tracks[part] = ChartMap.new()
	var note := ChartNote.new()
	note.time_ms = ms
	note.strength = strength
	note.pitch = pitch
	if end_ms:
		note.kind = ChartNote.Kind.HOLD
		note.end_time_ms = end_ms
	world.tracks[part].notes.append(note)


func _grid(bpm: int, meter: int, section_ms := 0) -> void:
	for i in bpm / 3:
		var beat := SongTiming.Beat.new()
		beat.time_ms = roundi(60000.0 * i / bpm)
		beat.beat = i
		beat.beat_in_bar = i % meter
		timing.beats.append(beat)
		if beat.beat_in_bar == 0:
			timing.downbeats.append(beat)
	if section_ms:
		timing.sections.append(SongTiming.Section.new())
		var section := SongTiming.Section.new()
		section.start_ms = section_ms
		timing.sections.append(section)


func _times(marks: Array[FlightPhrases.Mark]) -> Array:
	return marks.map(func(mark: FlightPhrases.Mark) -> int: return mark.time_ms)


func _kinds(marks: Array[FlightPhrases.Mark]) -> Array:
	return marks.map(func(mark: FlightPhrases.Mark) -> String: return mark.kind)
