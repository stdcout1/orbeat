extends TestCase


func test_open_enums_and_same_time_order_are_preserved() -> void:
	var doc := _core_map()
	doc.notes.append(
		{"type": "hold", "time_ms": -1, "lane": 0, "end_time_ms": 45, "end_kind": "future"}
	)
	var chart := ChartMap.parse(doc, "map.json") as ChartMap
	assert_true(chart != null)
	if not chart:
		return
	assert_eq(chart.lane_scheme, "future")
	assert_eq(chart.lane_names, PackedStringArray(["", "right"]))
	assert_eq(chart.notes.size(), 2)
	assert_eq(chart.notes[0].lane, 1)
	assert_eq(chart.notes[0].kind, ChartNote.Kind.TAP)
	assert_eq(chart.notes[0].sample, ChartNote.NO_SAMPLE)
	assert_true(chart.notes[0].beat.is_empty())
	assert_true(is_nan(chart.notes[0].strength))
	assert_eq(chart.notes[1].kind, ChartNote.Kind.HOLD)
	assert_eq(chart.notes[1].end_time_ms, 45)
	assert_eq(chart.notes[1].end_kind, "future")


func test_rejects_noninteger_core_fields_and_noncanonical_end_beats() -> void:
	for key in ["time_ms", "lane", "end_time_ms"]:
		for bad in [1.5, true, "1"]:
			var doc := _core_map()
			doc.notes[0][key] = bad
			_expect_error(doc, "integer")
	for beat in [[1, 0, 2], [1, 2, 4], [0, 1, 1], [0, -1, 2], [0, 0, 0], [0.5, 0, 1]]:
		var doc := _core_map()
		doc.notes[0].end_beat = beat
		_expect_error(doc, "beat")


func test_note_count_limit() -> void:
	var doc := _core_map()
	doc.notes.resize(1_000_001)
	_expect_error(doc, "limit")


func _core_map() -> Dictionary:
	return {
		"id": "synth.easy",
		"part": "synth",
		"tier": "easy",
		"level": 2,
		"lanes": {"count": 2, "scheme": "future", "names": [null, "right"]},
		"notes": [{"time_ms": -1.0, "type": "tap", "lane": 1.0}]
	}


func _expect_error(doc: Dictionary, reason: String) -> void:
	var result := ChartMap.parse(doc, "map.json")
	assert_true(result is ChartError)
	if result is ChartError:
		assert_eq(result.stage, "map")
		assert_eq(result.reason, reason)
		if reason != "limit":
			assert_true("map.json notes[0]" in result.detail)
