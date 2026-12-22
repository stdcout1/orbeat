extends TestCase


static func _open_space(_ms: float, _xy: Vector2) -> Dictionary:
	return {"pull": Vector2.ZERO, "contact_id": -1}


static func _wells(ms: float, xy: Vector2) -> Dictionary:
	var id := -1
	if ms < 0.0 or (ms >= 280.0 and ms < 370.0) or (ms >= 500.0 and ms < 550.0):
		id = 0
	elif ms >= 930.0 and ms < 1000.0 and xy.x > 1.0:
		id = 7
	return {"pull": Vector2.LEFT, "contact_id": id}


func test_countdown_allows_early_hits_without_penalties_or_distance() -> void:
	var flight := RaceFlight.new()
	flight.configure([50], 2000, _wells)
	assert_eq(flight.advance(-500.0, Vector2.ZERO, true), [])
	assert_eq(flight.errors, 0)
	assert_eq(flight.collisions, 0)
	assert_eq(flight.speed_mps, 25.0)
	assert_eq(flight.speed01, 0.3)
	assert_eq(
		flight.advance(-60.0, Vector2.ZERO, true), [{"kind": "hit", "time_ms": 50, "at_ms": -60.0}]
	)
	flight.advance(0.0, Vector2.ZERO, false)
	assert_eq(flight.distance_m, 0.0)
	assert_true(flight.speed_mps > 25.0)
	assert_eq(flight.streak, 1)
	flight.advance(280.0, Vector2.ZERO, false)
	assert_eq(flight.collisions, 1)
	assert_eq(flight.streak, 0)
	assert_true(flight.speed_mps < 25.0)


func test_judgement_includes_both_edges_and_expires_just_after() -> void:
	var flight := RaceFlight.new()
	for offset in [-110.0, -45.1, -45.0, 45.0, 45.1, 110.0]:
		flight.configure([500], 1200, _open_space)
		var at_ms: float = 500.0 + offset
		var kind := "perfect" if absf(offset) <= 45.0 else "hit"
		assert_eq(
			flight.advance(at_ms, Vector2.ZERO, true),
			[{"kind": kind, "time_ms": 500, "at_ms": at_ms}]
		)
		assert_eq(flight.hits, 1)
	flight.configure([500], 1200, _open_space)
	assert_eq(flight.advance(389.9, Vector2.ZERO, true)[0].kind, "stray")
	assert_eq(flight.advance(610.0, Vector2.ZERO, false), [])
	assert_eq(
		flight.advance(610.1, Vector2.ZERO, true),
		[
			{"kind": "miss", "time_ms": 500, "at_ms": 610.0},
			{"kind": "stray", "time_ms": -1, "at_ms": 610.1},
		]
	)
	assert_eq(flight.errors, 2)
	assert_eq(flight.misses, 1)


func test_one_late_attempt_pays_only_the_soft_miss_even_after_a_stall() -> void:
	var flight := RaceFlight.new()
	for late: float in [0.001, 15.0, 100.0, 100.001]:
		flight.configure([500], 1200, _open_space)
		var events := flight.advance(610.0 + late, Vector2.ZERO, true)
		assert_eq(events[0].kind, "miss")
		assert_eq(events[1].kind, "stray")
		assert_eq(flight.errors, 1)
		assert_eq(flight.hits, 0)
		var after_miss := 25.0 - 2.5 * exp(-late / 2200.0)
		var expected := after_miss if late <= 100.0 else after_miss - 7.0
		assert_almost_eq(flight.pace, expected)
		flight.advance(610.0 + late, Vector2.ZERO, true)
		assert_almost_eq(flight.pace, maxf(expected - 7.0, 10.0))
		assert_eq(flight.errors, 2)


func test_a_valid_hit_uses_the_next_note_and_ends_miss_grace() -> void:
	var flight := RaceFlight.new()
	flight.configure([500, 735], 1200, _open_space)
	flight.advance(611.0, Vector2.ZERO, false)
	assert_eq(flight.advance(625.0, Vector2.ZERO, true)[0].kind, "hit")
	var earned := flight.pace
	flight.advance(625.0, Vector2.ZERO, true)
	assert_almost_eq(flight.pace, earned - 7.0)
	assert_eq(flight.hits, 1)
	assert_eq(flight.misses, 1)


func test_miss_grace_does_not_carry_into_a_new_race() -> void:
	var flight := RaceFlight.new()
	flight.configure([500], 1200, _open_space)
	flight.advance(611.0, Vector2.ZERO, false)
	flight.configure([500], 1200, _open_space)
	flight.advance(1.0, Vector2.ZERO, true)
	assert_eq(flight.pace, 18.0)


func test_one_press_takes_one_nearest_group_with_earlier_ties() -> void:
	var flight := RaceFlight.new()
	flight.configure([300, 300, 380, 420], 1000, _open_space)
	assert_eq(flight.advance(340.0, Vector2.ZERO, true)[0].time_ms, 300)
	assert_eq(flight.advance(415.0, Vector2.ZERO, true)[0].time_ms, 420)
	assert_eq(flight.advance(440.0, Vector2.ZERO, true)[0].time_ms, 380)
	assert_eq(flight.hits, 3)
	assert_eq(flight.streak, 3)
	var boosted := flight.speed_mps
	assert_eq(flight.advance(441.0, Vector2.ZERO, true)[0].kind, "stray")
	assert_true(flight.speed_mps < boosted)
	assert_eq(flight.streak, 0)
	assert_eq(flight.best_streak, 3)
	assert_eq(flight.advance(1000.0, Vector2.ZERO, false), [])


func test_stall_orders_misses_and_crashes_and_only_charges_each_contact_once() -> void:
	var flight := RaceFlight.new()
	flight.configure([0, 100, 200, 580, 1000], 1600, _wells)
	flight.advance(0.0, Vector2.ZERO, true)
	assert_eq(
		flight.advance(1000.0, Vector2.RIGHT, true),
		[
			{"kind": "miss", "time_ms": 100, "at_ms": 210.0},
			{"kind": "crash", "time_ms": -1, "at_ms": 280.0},
			{"kind": "miss", "time_ms": 200, "at_ms": 310.0},
			{"kind": "miss", "time_ms": 580, "at_ms": 690.0},
			{"kind": "crash", "time_ms": -1, "at_ms": 930.0},
			{"kind": "perfect", "time_ms": 1000, "at_ms": 1000.0},
		]
	)
	assert_eq(flight.misses, 3)
	assert_eq(flight.collisions, 2)
	assert_eq(flight.errors, 0)
	assert_eq(flight.streak, 1)
	assert_eq(flight.advance(1000.0, Vector2.ZERO, false), [])


func test_common_finish_resolves_only_playable_groups_then_freezes() -> void:
	var flight := RaceFlight.new()
	flight.configure([-5, 980, 1003, 1004], 1003, _open_space)
	assert_eq(
		flight.advance(1003.0, Vector2.RIGHT, true),
		[
			{"kind": "perfect", "time_ms": 1003, "at_ms": 1003.0},
			{"kind": "miss", "time_ms": 980, "at_ms": 1003.0},
		]
	)
	assert_true(flight.finished)
	assert_eq(flight.streak, 0)
	assert_eq(flight.best_streak, 1)
	var final_xy := flight.xy
	assert_eq(flight.advance(3000.0, Vector2.LEFT, true), [])
	assert_eq(flight.xy, final_xy)
	assert_almost_eq(flight.distance_m, 25.075)
	assert_eq(flight.errors, 0)
	flight.configure([1003], 1003, _open_space)
	assert_false(flight.finished)
	assert_eq(flight.xy, Vector2.ZERO)
	assert_eq(flight.best_streak, 0)
	assert_eq(flight.hits, 0)
	assert_eq(flight.misses, 0)
	assert_eq(flight.advance(2000.0, Vector2.ZERO, false)[0].at_ms, 1003.0)
	assert_almost_eq(flight.distance_m, 25.075)
	assert_true(flight.speed_mps < 25.0)


func test_steering_normalizes_diagonals_and_overcomes_a_small_tug() -> void:
	var flight := RaceFlight.new()
	flight.configure([], 4000, _open_space)
	flight.advance(400.0, Vector2.ONE, false)
	assert_almost_eq(flight.xy.x, flight.xy.y)
	assert_true(flight.xy.length() > 1.4 and flight.xy.length() <= 2.0)
	flight.advance(2000.0, Vector2.ONE, false)
	assert_eq(flight.xy, Vector2(4.5, 2.0))
	flight.advance(4000.0, -Vector2.ONE, false)
	assert_eq(flight.xy.y, -2.0)
	flight.configure([], 2000, _wells)
	flight.advance(500.0, Vector2.ZERO, false)
	assert_eq(flight.pull, Vector2.LEFT)
	assert_true(flight.xy.x < 0.0 and flight.xy.x > -0.6)
	flight.advance(1000.0, Vector2.RIGHT, false)
	assert_true(flight.xy.x > 1.0)


func test_speed_caps_and_recovers_toward_cruise() -> void:
	var flight := RaceFlight.new()
	flight.configure([0, 50, 100, 150, 200, 250, 300, 350, 400, 450], 8000, _open_space)
	for ms in range(0, 500, 50):
		flight.advance(ms, Vector2.ZERO, true)
	assert_eq(flight.speed_mps, 60.0)
	assert_eq(flight.speed01, 1.0)
	flight.advance(3500.0, Vector2.ZERO, false)
	assert_true(flight.speed_mps > 25.0 and flight.speed_mps < 60.0)
	for ms in range(3600, 4800, 100):
		flight.advance(ms, Vector2.ZERO, true)
	assert_eq(flight.speed_mps, 10.0)
	assert_eq(flight.speed01, 0.0)
	flight.advance(8000.0, Vector2.ZERO, false)
	assert_true(flight.speed_mps > 10.0 and flight.speed_mps < 25.0)


func test_clean_run_outdistances_errors_at_the_same_end_time() -> void:
	var clean := RaceFlight.new()
	var errors := RaceFlight.new()
	for flight in [clean, errors]:
		flight.configure([200, 700, 1200], 2500, _open_space)
		flight.advance(200.0, Vector2.ZERO, true)
		flight.advance(700.0, Vector2.ZERO, flight == clean)
		flight.advance(900.0, Vector2.ZERO, flight == errors)
		flight.advance(1200.0, Vector2.ZERO, true)
		flight.advance(2500.0, Vector2.ZERO, false)
	assert_true(clean.distance_m > 62.5)
	assert_true(clean.distance_m > errors.distance_m)
	assert_eq(errors.misses, 1)
	assert_eq(errors.errors, 1)


func test_distance_and_motion_match_when_frames_split_the_same_input() -> void:
	var stalled := RaceFlight.new()
	var smooth := RaceFlight.new()
	for flight in [stalled, smooth]:
		flight.configure([0, 125, 300, 710, 1000], 1703, _wells)
		flight.advance(0.0, Vector2.ZERO, true)
		if flight == smooth:
			for i in range(1, 43):
				flight.advance(i * 1000.0 / 60.0, Vector2.RIGHT, false)
		flight.advance(710.25, Vector2.RIGHT, true)
		if flight == smooth:
			for i in range(43, 103):
				flight.advance(i * 1000.0 / 60.0, Vector2.UP, false)
		flight.advance(1703.0, Vector2.UP, false)
	assert_eq(stalled.collisions, 2)
	assert_eq(stalled.xy, smooth.xy)
	assert_almost_eq(stalled.distance_m, smooth.distance_m)
	assert_almost_eq(stalled.speed_mps, smooth.speed_mps)
