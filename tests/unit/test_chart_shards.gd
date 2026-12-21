extends TestCase

const SONG := "res://songs/dawnline/package"
const KIND := ShardField.Kind


func test_both_orbs_receive_every_full_normal_note_in_order() -> void:
	var package := M2mPackage.load(SONG) as M2mPackage
	if not package:
		fail("the committed song package must load")
		return
	assert_eq(package.title, "Dawnline")
	var chart := package.load_map("full.normal") as ChartMap
	if not chart:
		fail("the committed full.normal chart must load")
		return
	assert_eq(chart.notes.size(), 714)
	var rows := ChartShards.rows(chart)
	assert_eq(rows.size(), chart.notes.size() * 2)
	if rows.size() != chart.notes.size() * 2:
		return
	var kinds := {
		"drums": KIND.SMASH, "bass": KIND.SLICE, "guitar": KIND.SLICE, "vocals": KIND.SLICE
	}
	var chords := 0
	for i in chart.notes.size():
		var note := chart.notes[i]
		if i > 0 and note.time_ms == chart.notes[i - 1].time_ms:
			chords += 1
		var kind: Variant = kinds.get(note.part)
		assert_eq(rows[2 * i], [note.time_ms, note.lane, kind], "orb A, note %d" % i)
		assert_eq(rows[2 * i + 1], [note.time_ms, note.lane + 4, kind], "orb B, note %d" % i)
	assert_eq(chords, 206)


func test_shared_event_chord_and_nearby_melody_stay_separate() -> void:
	var chart := ChartMap.new()
	chart.lane_count = 4
	chart.notes = [_tap(75, 3, "drums"), _tap(75, 0, "drums"), _tap(85, 1, "guitar")]
	assert_eq(
		ChartShards.rows(chart),
		[
			[75, 3, KIND.SMASH],
			[75, 7, KIND.SMASH],
			[75, 0, KIND.SMASH],
			[75, 4, KIND.SMASH],
			[85, 1, KIND.SLICE],
			[85, 5, KIND.SLICE],
		]
	)


func test_every_pair_has_distinct_speeds_colours_and_balanced_preview() -> void:
	var package := M2mPackage.load(SONG) as M2mPackage
	var rows := ChartShards.rows(package.load_map("full.normal"))
	var origins := PackedVector3Array()
	origins.resize(8)
	var flights := ChartShards.flights(rows, origins)
	assert_eq(flights.size(), rows.size())
	var left_longer := 0
	var left_preview := 0.0
	for i in range(0, rows.size(), 2):
		var a := flights[i]
		var b := flights[i + 1]
		var gap := absf(a.travel_ms - b.travel_ms)
		assert_true(gap >= 220.0 and gap <= 360.0, "staggered pair %d" % i)
		assert_eq(a.travel_ms + b.travel_ms, 3600.0)
		left_preview += a.travel_ms
		if a.travel_ms > b.travel_ms:
			left_longer += 1
		var distance_a := a.start.length()
		var distance_b := b.start.length()
		assert_true(absf(distance_a - distance_b) > 2.0, "distinct reaches at %d" % i)
		var speed_a := 1000.0 * distance_a / a.travel_ms
		var speed_b := 1000.0 * distance_b / b.travel_ms
		assert_true(absf(speed_a - speed_b) > 1.0, "distinct speeds at %d" % i)
		assert_true(a.hue >= 0.78 and a.hue < 1.0, "warm left crystal")
		assert_true(b.hue >= 0.2 and b.hue <= 0.46, "cool right crystal")
	assert_eq(absi(left_longer * 2 - 714), 0)
	assert_almost_eq(left_preview / 714, 1800.0, 0.5)


func test_repeated_lane_varies_reproducibly_without_overtaking() -> void:
	var chart := ChartMap.new()
	chart.lane_count = 4
	for i in 24:
		chart.notes.append(_tap(i * 444, 0, "drums"))
	var rows := ChartShards.rows(chart)
	var targets := PackedVector3Array()
	targets.resize(8)
	var flights := ChartShards.flights(rows, targets)
	var replay := ChartShards.flights(rows, targets)
	for i in flights.size():
		var flight := flights[i]
		assert_eq(replay[i].start, flight.start)
		assert_eq(replay[i].travel_ms, flight.travel_ms)
		assert_eq(replay[i].hue, flight.hue)
		if i < 2:
			continue
		var previous := flights[i - 2]
		assert_true(flight.hue != previous.hue)
		assert_true(flight.travel_ms != previous.travel_ms)
		assert_false(flight.start.normalized().is_equal_approx(previous.start.normalized()))
		var remaining := (flight.travel_ms - 444.0) / previous.travel_ms
		assert_true(remaining < 1.0, "spawn order")
		assert_true(previous.start.length() * remaining < flight.start.length(), "tip order")


func _tap(time_ms: int, lane: int, part: String) -> ChartNote:
	var note := ChartNote.new()
	note.time_ms = time_ms
	note.lane = lane
	note.part = part
	note.event = "e%d" % time_ms
	return note
