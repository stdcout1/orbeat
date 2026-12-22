extends TestCase

const SONG := "res://songs/dawnline/package"


func test_flow_and_practice_share_the_race_course_but_never_rewrite_the_song() -> void:
	var package := M2mPackage.load(SONG) as M2mPackage
	var course := RaceCourse.new()
	var chart := package.load_map("full.normal") as ChartMap
	var world := SongWorld.build(package, SONG.get_base_dir(), [], chart)
	course.updraft = true
	course.moon_fork = true
	course.configure(package, world, null)
	var practice := RaceRhythm.new(chart, package.timing, course, true)
	var flow := RaceRhythm.new(chart, package.timing, course)
	assert_eq(practice.times.size(), 255)
	assert_eq(flow.times.size(), 384)
	assert_eq(ChartShards.race_times(chart).size(), 508)
	for at in practice.times:
		assert_eq((at - 125) % 500, 0)
		assert_true(at in flow.times)
	var hard := package.load_map("full.hard") as ChartMap
	var dense := RaceRhythm.new(hard, package.timing, course)
	assert_eq(dense.times.size(), 566)
	assert_true(dense.accents.is_empty())
	course.free()


func test_practice_follows_the_tempo_change_and_can_play_a_syncopated_map() -> void:
	var source := "res://tests/fixtures/m2m/song_tempo_change/package"
	var timing := (M2mPackage.load(source) as M2mPackage).timing
	var course := RaceCourse.new()
	var chart := ChartMap.new()
	for beat in [54.4, 54.7, 56.8, 57.2]:
		var note := ChartNote.new()
		note.time_ms = roundi(timing.ms_at_beat(beat))
		chart.notes.append(note)
	var syncopated := RaceRhythm.new(chart, timing, course, true)
	assert_eq(syncopated.times.size(), 3)
	for beat in [58.89, 59.10]:
		var note := ChartNote.new()
		note.time_ms = roundi(timing.ms_at_beat(beat))
		chart.notes.append(note)
	var practice := RaceRhythm.new(chart, timing, course, true)
	assert_eq(practice.times, PackedInt64Array([chart.notes[-1].time_ms]))
	course.free()


func test_only_positive_main_beat_changes_get_the_bonus_and_reset_on_replay() -> void:
	var flight := RaceFlight.new()
	var empty := func(_ms: float, _xy: Vector2) -> Dictionary:
		return {"pull": Vector2.ZERO, "contact_id": -1}
	flight.configure([0], 1500, empty, {0: true})
	flight.advance(0, Vector2.ZERO, true)
	assert_eq(flight.pace, 32.5)
	flight.configure([0], 1500, empty, {0: true})
	flight.advance(65, Vector2.ZERO, true)
	assert_eq(flight.pace, 29.5)
	flight.configure([0], 110, empty, {0: true})
	flight.advance(110, Vector2.ZERO, false)
	assert_eq(flight.pace, 22.5)
	flight.configure([0], 1500, empty)
	flight.advance(0, Vector2.ZERO, true)
	assert_eq(flight.pace, 30.0)


func test_a_cut_removes_the_whole_group_even_when_it_leads_the_chart() -> void:
	var chart := ChartMap.new()
	chart.tier = "normal"
	chart.lane_count = 4
	for at in [375, 405, 625, 875, 875, 875, 1125, 1375]:
		var note := ChartNote.new()
		note.time_ms = at
		note.lane = chart.notes.size() % 4
		chart.notes.append(note)
	var field := ShardField.new()
	field.configure_solo(chart, 0.5, PackedInt64Array([625, 1125]))
	field.advance_solo(0, Vector3.ZERO)
	assert_eq(field.active_count(), 2)
	assert_eq(field.solo_mass(625), 1)
	assert_true(field.judge_solo(375, true, 375) == null)
	assert_true(field.judge_solo(875, true, 875) == null)
	assert_true(field.judge_solo(1375, true, 1375) == null)
	field.free()
