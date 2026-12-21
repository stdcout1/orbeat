extends TestCase

const SONG := "res://songs/dawnline/package"


func test_dawnline_full_tiers_have_one_press_per_onset() -> void:
	var package := M2mPackage.load(SONG) as M2mPackage
	var field := ShardField.new()
	var groups := {"easy": 261, "normal": 508, "hard": 566, "expert": 714}
	var chords := {"easy": [0, 0], "normal": [96, 55], "hard": [196, 217], "expert": [196, 217]}
	for tier: String in groups:
		var chart := package.load_map(package.find_map("full", tier).id) as ChartMap
		var times := ChartShards.solo_times(chart)
		assert_eq(times.size(), groups[tier], tier)
		assert_eq(ChartShards.race_times(chart), times, tier)
		assert_eq(times[0], 125, tier)
		assert_eq(times[-1], 142125, tier)
		field.configure_solo(chart, 0.4)
		var row := 0
		var expired := 0
		var masses := []
		for i in times.size():
			var ms := times[i]
			field.judge_solo(ms, true, ms)
			field.advance_solo(ms, Vector3.ZERO)
			var first := row
			while row < chart.notes.size() and chart.notes[row].time_ms == ms:
				row += 1
			masses.append(row - first)
			assert_eq(field.solo_mass(ms), row - first, tier)
			while times[expired] <= ms - ShardField.FX_MS:
				expired += 1
			assert_eq(field.burst_count(), i + 1 - expired, tier)
		assert_eq(row, chart.notes.size(), tier)
		assert_eq([masses.count(2), masses.count(3)], chords[tier], tier)
	field.free()


func test_hold_releases_are_not_presses_and_adjacent_ms_are_separate() -> void:
	var chart := ChartMap.new()
	chart.lane_count = 7
	assert_eq(ChartShards.solo_times(chart), PackedInt64Array())
	var hold := _tap(0, 6)
	hold.kind = ChartNote.Kind.HOLD
	hold.end_time_ms = 900
	chart.notes = [hold, _tap(0, 0), _tap(1, 3)]
	assert_eq(ChartShards.solo_times(chart), PackedInt64Array([0, 1]))


func test_roll_shares_one_single_pearl_without_moving_chart_rows() -> void:
	var chart := ChartMap.new()
	chart.lane_count = 4
	chart.notes = [_tap(0, 0), _tap(37, 1), _tap(90, 2), _tap(91, 3)]
	var times := ChartShards.race_times(chart)
	assert_eq(times, PackedInt64Array([0, 91]))
	var field := ShardField.new()
	field.configure_solo(chart, 0.2, times)
	assert_eq(field.solo_mass(0), 1)
	field.advance_solo(0, Vector3.ZERO)
	assert_eq(field.active_count(), 2)
	field.judge_solo(0, true, 24)
	field.advance_solo(24, Vector3.ZERO)
	assert_eq(field.burst_count(), 1)
	assert_eq(ChartShards.solo_times(chart), PackedInt64Array([0, 37, 90, 91]))
	field.free()


func test_solo_mass_is_peak_distinct_lanes_at_one_exact_time() -> void:
	var chart := ChartMap.new()
	chart.lane_count = 4
	chart.notes = [
		_tap(0, 0),
		_tap(37, 1),
		_tap(37, 1),
		_tap(37, 2),
		_tap(37, 3),
		_tap(90, 2),
		_tap(91, 0),
		_tap(91, 3),
		_tap(100, 1)
	]
	for note in chart.notes:
		note.event = "same-event"
	var field := ShardField.new()
	field.configure_solo(chart, 0.2, ChartShards.race_times(chart))
	assert_eq(field.solo_mass(0), 3)
	assert_eq(field.solo_mass(91), 2)
	assert_eq(field.solo_mass(37), 1, "not a playable time")
	assert_eq(field.solo_mass(-1), 1)
	assert_eq(field.solo_mass(101), 1)
	field.judge_solo(0, true, 0)
	field.advance_solo(80, Vector3.ZERO)
	assert_eq(field.wisps.size(), 1)
	assert_eq(field.burst_count(), 1)
	assert_eq(field.active_count(), 1)
	field.free()


func test_solo_instrument_follows_part_and_piece_not_pilot_or_lane() -> void:
	var chart := ChartMap.new()
	chart.lane_count = 4
	chart.part = "drums"
	chart.piece = "kick"
	chart.notes = [_tap(0, 0), _tap(91, 1), _tap(182, 2), _tap(273, 3)]
	chart.notes[1].piece = "snare"
	chart.notes[2].part = "guitar"
	chart.notes[3].part = "drums"
	chart.notes[3].piece = "kick"
	var field := ShardField.new()
	field.configure_solo(chart, 0.2)
	var kick := field.flight_at(0).hue
	assert_false(kick == field.flight_at(1).hue)
	assert_false(kick == field.flight_at(2).hue)
	field.configure_solo(chart, 0.7)
	assert_eq(kick, field.flight_at(3).hue)
	field.free()


func test_moving_chord_waits_at_the_orb_for_late_judgement() -> void:
	var chart := ChartMap.new()
	chart.lane_count = 9
	chart.notes = [_tap(0, 8), _tap(0, 1), _tap(0, 5)]
	var field := ShardField.new()
	field.configure_solo(chart, 0.8)
	assert_true(field.max_travel_ms > 110.0)
	field.advance_solo(-field.max_travel_ms - 1, Vector3.ZERO)
	assert_eq(field.active_count(), 0)
	field.advance_solo(-field.max_travel_ms, Vector3.ZERO)
	assert_eq(field.active_count(), 1)
	var starts := []
	for i in 3:
		var start := field.position_at(i, -field.max_travel_ms)
		assert_false(start in starts)
		starts.append(start)
	var target := Vector3(4.5, -2, 0)
	field.advance_solo(0, target)
	for i in 3:
		assert_eq(field.position_at(i, 0), target)
	field.advance_solo(110, Vector3(4, -2, 0))
	assert_eq(field.position_at(1, 110), Vector3(4, -2, 0))
	assert_eq(field.active_count(), 1)
	assert_eq(field.burst_count(), 0)
	field.judge_solo(0, true, 110)
	field.advance_solo(110, target)
	assert_eq(field.active_count(), 0)
	assert_eq(field.burst_count(), 1)
	field.advance_solo(110 + ShardField.FX_MS - 1, target)
	assert_eq(field.burst_count(), 1)
	field.advance_solo(110 + ShardField.FX_MS, target)
	assert_eq(field.burst_count(), 0)
	field.free()


func test_early_hit_does_not_resolve_a_nearby_group_or_reappear_on_beat() -> void:
	var chart := ChartMap.new()
	chart.lane_count = 1
	chart.notes = [_tap(100, 0), _tap(101, 0)]
	var field := ShardField.new()
	field.configure_solo(chart, 0.2)
	assert_false(field.flight_at(0).start == field.flight_at(1).start)
	field.judge_solo(100, true, -10)
	for ms in [-10, 100, 211]:
		field.advance_solo(ms, Vector3.ZERO)
		assert_eq(field.burst_count(), 1)
		assert_eq(field.active_count(), 1)
	field.judge_solo(101, false, 211.5)
	field.advance_solo(211.5, Vector3.ZERO)
	assert_eq(field.active_count(), 1)
	assert_eq(field.burst_count(), 1)
	field.advance_solo(-10 + ShardField.FX_MS, Vector3.ZERO)
	assert_eq(field.burst_count(), 0)
	assert_eq(field.active_count(), 1)
	field.advance_solo(211.5 + ShardField.FX_MS, Vector3.ZERO)
	assert_eq(field.active_count(), 0)
	field.free()


func test_pool_covers_escaping_pearl_overlapping_the_next_chord() -> void:
	var chart := ChartMap.new()
	chart.lane_count = 2
	var field := ShardField.new()
	chart.notes = [_tap(0, 0), _tap(0, 1)]
	field.configure_solo(chart, 0.1)
	var next := int(field.max_travel_ms + ShardField.FX_MS + 100)
	chart.notes.append_array([_tap(next, 0), _tap(next, 1)])
	field.configure_solo(chart, 0.1)
	assert_true(field.pool_capacity() >= 2)
	field.judge_solo(0, false, 110)
	field.advance_solo(next - field.max_travel_ms, Vector3.RIGHT)
	assert_eq(field.active_count(), 2)
	assert_eq(field.burst_count(), 0)
	field.advance_solo(110 + ShardField.FX_MS, Vector3.RIGHT)
	assert_eq(field.active_count(), 1)
	field.free()


func test_stall_can_resolve_several_expired_groups_on_the_same_frame() -> void:
	var chart := ChartMap.new()
	chart.lane_count = 1
	chart.notes = [_tap(0, 0), _tap(3000, 0), _tap(6000, 0)]
	var field := ShardField.new()
	field.configure_solo(chart, 0.2)
	for time_ms in ChartShards.solo_times(chart):
		field.judge_solo(time_ms, false, 6200.0)
	field.advance_solo(6200.0, Vector3.ZERO)
	assert_eq(field.active_count(), 3)
	field.advance_solo(6200.0 + ShardField.FX_MS, Vector3.ZERO)
	assert_eq(field.active_count(), 0)
	field.free()


func _tap(time_ms: int, lane: int) -> ChartNote:
	var note := ChartNote.new()
	note.time_ms = time_ms
	note.lane = lane
	return note
