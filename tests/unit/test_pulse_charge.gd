extends TestCase

var _field := ShardField.new()


func after_each() -> void:
	_field.free()


func test_negative_lead_charges_once_per_group_and_peaks_at_the_onset() -> void:
	_configure([0, 0, 37, 90, 91, 91, 125, 216])
	assert_eq(_field.charge_style, 2)
	assert_eq(_visible(-ShardField.CHARGE_MS), 0)
	assert_eq(_visible(-180.0), 1)
	assert_almost_eq(_field._charge_at(0, -180.0).r, 0.5)
	assert_eq(_visible(0.0), 1)
	assert_eq(_field._charge_at(0, 0.0), Color(1.0, 1.0, 2.0, 1.0))
	assert_eq(_visible(37.0), 2)
	assert_eq(_field._charge_at(0, 45.0).g, 0.5)
	assert_eq(_field._charge_at(4, 45.0).g, 0.0)
	assert_eq(_field._charge_at(0, 46.0).g, 0.0)
	assert_eq(_field._charge_at(4, 46.0).g, 0.5)
	assert_eq(_field._charge_at(4, 91.0).g, 1.0)
	assert_almost_eq(_field._charge_at(7, 153.5).r, 0.5)
	assert_eq(_field._charge_at(7, 216.0).g, 1.0)


func test_gold_tracks_race_flight_including_fractional_window_edges() -> void:
	var flight := RaceFlight.new()
	for offset: float in [-110.0, -45.001, -45.0, -12.0, 0.0, 20.0, 45.0, 45.001, 109.0]:
		_configure([500])
		flight.configure([500], 1200, _open_space)
		var ms := 500.0 + offset
		var event := flight.advance(ms, Vector2.RIGHT, true)[0]
		var light := _field._charge_at(0, ms).g
		assert_eq(light > 0.0, event.kind == "perfect", str(offset))
		assert_eq(light == 1.0, offset == 0.0)
		_field.judge_solo(event.time_ms, true, event.at_ms)
		assert_eq(_field._charge_at(0, ms).g, light)
		assert_eq(_field._charge_at(0, ms).r == 1.0, event.kind == "perfect")


func test_early_hit_fades_without_finishing_or_relighting_on_the_beat() -> void:
	_configure([125, 216])
	_field.judge_solo(125, true, 79.0)
	var first := _field._charge_at(0, 79.0)
	assert_true(first.r < 1.0)
	for ms in [80.0, 100.0, 125.0]:
		var cooling := _field._charge_at(0, ms)
		assert_eq(cooling.r, first.r)
		assert_eq(cooling.g, 0.0)
		assert_true(cooling.a < first.a)
	assert_eq(_visible(145.0), 1)
	assert_eq(_field._charge_at(1, 216.0).g, 1.0)
	assert_true(_field._charge_at(0, 55.0).r < first.r)


func test_expiry_and_forced_finish_do_not_flash_again() -> void:
	_configure([500])
	var late := _field._charge_at(0, 546.0)
	assert_eq(late.g, 0.0)
	assert_true(late.r > 1.0)
	assert_true(_field._charge_at(0, 590.0).a < late.a)
	assert_eq(_visible(609.9), 1)
	assert_eq(_visible(610.0), 0)
	_field.judge_solo(500, false, 501.0)
	assert_eq(_visible(500.0), 1)
	assert_eq(_visible(501.0), 0)
	assert_eq(_visible(520.0), 0)
	assert_eq(_field.active_count(), 1)


func test_catch_tugs_then_leaves_only_the_next_groups_wake() -> void:
	_configure([0, 0, 37, 375])
	_field.judge_solo(0, true, 0.0)
	_visible(90.0)
	assert_eq(_field.wisps.size(), 1)
	assert_eq(_field._trails.multimesh.visible_instance_count, 2)
	assert_eq(_visible(ShardField.FEED_MS), 1)
	assert_eq(_field.wisps.size(), 0)
	assert_true(_field.infusion.y > 0.0)
	assert_eq(_field._trails.multimesh.visible_instance_count, 1)


func test_style_switch_preserves_absorption_and_non_race_fields() -> void:
	_configure([0, 125])
	_field.judge_solo(0, true, 0.0)
	var wisps: PackedVector3Array
	for style in [1, 0, 2]:
		_field.charge_style = style
		assert_eq(_visible(90.0), 0 if style == 0 else 1)
		if style != 0:
			assert_eq(_field._charge_at(1, 90.0).b, float(style))
		assert_eq(_field.burst_count(), 1)
		assert_eq(_field.wisps.size(), 1)
		if style == 1:
			wisps = _field.wisps.duplicate()
		assert_eq(_field.wisps, wisps)
	_field.configure([[100, 0, ShardField.Kind.COMBO]], [Vector3.UP], [Vector3.ZERO])
	_field.advance(100)
	assert_eq(_field.active_count(), 1)
	assert_eq(_field._charges, null)


func _configure(times: Array[int]) -> void:
	var chart := ChartMap.new()
	chart.lane_count = 4
	for ms in times:
		var note := ChartNote.new()
		note.time_ms = ms
		note.lane = chart.notes.size() % chart.lane_count
		chart.notes.append(note)
	_field.configure_solo(chart, 0.3, ChartShards.race_times(chart))


func _visible(ms: float) -> int:
	_field.advance_solo(ms, Vector3(1.2, -0.7, 0.0))
	return _field._charges.multimesh.visible_instance_count


static func _open_space(_ms: float, _xy: Vector2) -> Dictionary:
	return {"pull": Vector2.ZERO, "contact_id": -1}
