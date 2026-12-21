extends TestCase

const START_A := Vector3(-8.0, 6.0, -12.0)
const START_B := Vector3(8.0, -6.0, -12.0)
const ORB_A := Vector3(-1.81, 0.11, 0.0)
const ORB_B := Vector3(1.73, -0.1, 0.0)
const KIND := ShardField.Kind

var _field := ShardField.new()


func after_each() -> void:
	_field.free()


func test_leading_tip_reaches_each_target_at_the_chart_time() -> void:
	_field.configure(
		[[1000.25, 0, KIND.SMASH], [1000.25, 1, KIND.SLICE]],
		[START_A, START_B],
		[ORB_A, ORB_B],
		800.0
	)
	assert_true(_field.position_at(0, 200.25).is_equal_approx(START_A))
	assert_true(_field.position_at(1, 600.25).is_equal_approx((START_B + ORB_B) / 2.0))
	assert_eq(_field.position_at(0, 1000.25), ORB_A)
	assert_eq(_field.position_at(1, 1000.25), ORB_B)


func test_moving_one_target_steers_its_shards_without_moving_the_entrances() -> void:
	_field.configure(
		[[1000, 0, KIND.SMASH], [1000, 1, KIND.SLICE], [1500, 0, KIND.SMASH]],
		[START_A, START_B],
		[ORB_A, ORB_B],
		800.0
	)
	var dodge := ORB_A + Vector3(0.3, 1.1, 0.0)
	_field.aim(0, dodge)
	assert_eq(_field.position_at(0, 200.0), START_A)
	assert_true(_field.position_at(0, 600.0).is_equal_approx((START_A + dodge) / 2.0))
	assert_eq(_field.position_at(0, 1000.0), dodge)
	assert_eq(_field.position_at(1, 1000.0), ORB_B)
	assert_eq(_field.position_at(2, 1500.0), dodge)
	_field.aim(0, ORB_A)
	assert_eq(_field.position_at(0, 1000.0), ORB_A)


func test_spawn_and_despawn_include_both_endpoints_and_allow_seeking() -> void:
	_field.configure([[1200, 0, KIND.COMBO]], [START_A], [ORB_A], 1000.0)
	_field.advance(199.99)
	assert_eq(_field.active_count(), 0)
	_field.advance(200.0)
	assert_eq(_field.active_count(), 1)
	_field.advance(1200.0)
	assert_eq(_field.active_count(), 1)
	_field.advance(1200.01)
	assert_eq(_field.active_count(), 0)
	_field.advance(777.0)
	assert_eq(_field.active_count(), 1)


func test_only_explicit_responses_play_after_arrival() -> void:
	_field.configure(
		[[500, 0, KIND.SMASH], [500, 1, KIND.SLICE], [500, 0, KIND.COMBO]],
		[START_A, START_B],
		[ORB_A, ORB_B]
	)
	_field.shatter(0)
	_field.bounce(1)
	_field.advance(499.99)
	assert_eq(_field.active_count(), 3)
	assert_eq(_field.burst_count(), 0)
	_field.advance(516.67)
	assert_eq(_field.active_count(), 1)
	assert_eq(_field.burst_count(), 1)
	_field.advance(500.0 + ShardField.FX_MS)
	assert_eq(_field.active_count(), 0)
	assert_eq(_field.burst_count(), 0)


func test_pool_reuses_peak_overlap_across_a_long_chart_and_reloads() -> void:
	var rows := []
	for i in 500:
		rows.append([2000 * i, 0, KIND.SLICE])
		rows.append([2000 * i, 1, KIND.SLICE])
	_field.configure(rows, [START_A, START_B], [ORB_A, ORB_B], 2000.0 - ShardField.FX_MS)
	assert_eq(_field.pool_capacity(), 2)
	for i in rows.size():
		_field.bounce(i)
	for beat in 500:
		_field.advance(beat * 2000.0 + ShardField.FX_MS)
		assert_eq(_field.active_count(), 0 if beat == 499 else 2)
	assert_eq(_field.pool_capacity(), 2)
	_field.configure([], [], [])
	_field.advance(0.0)
	assert_eq(_field.active_count(), 0)
	assert_eq(_field.pool_capacity(), 0)


func test_later_hit_can_spawn_first_and_seek_back_to_its_exact_start() -> void:
	var flights: Array[ShardField.Flight] = [
		ShardField.Flight.new(START_A, 800.0, 0.92),
		ShardField.Flight.new(START_B, 1200.0, 0.31),
	]
	_field.configure_flights(
		[[1000.25, 0, KIND.SLICE], [1100.25, 1, KIND.SLICE]], flights, [ORB_A, ORB_B]
	)
	assert_eq(_field.max_travel_ms, 1200.0)
	assert_eq(_field.flight_at(0).travel_ms, 800.0)
	assert_eq(_field.flight_at(1).hue, 0.31)
	_field.advance(-99.76)
	assert_eq(_field.active_count(), 0)
	_field.advance(-99.75)
	assert_eq(_field.active_count(), 1)
	assert_eq(_field.position_at(1, -99.75), START_B)
	_field.advance(200.25)
	assert_eq(_field.active_count(), 2)
	assert_eq(_field.position_at(0, 200.25), START_A)
	assert_true(_field.position_at(1, 500.25).is_equal_approx((START_B + ORB_B) / 2.0))
	assert_eq(_field.position_at(0, 1000.25), ORB_A)
	assert_eq(_field.position_at(1, 1100.25), ORB_B)
	_field.advance(1100.26)
	assert_eq(_field.active_count(), 0)
	_field.advance(200.24)
	assert_eq(_field.active_count(), 1)


func test_long_flight_overlaps_an_early_bounce_even_after_a_short_flight() -> void:
	var flights: Array[ShardField.Flight] = [
		ShardField.Flight.new(START_A, 100.0, 0.8),
		ShardField.Flight.new(START_B, 200.0, 0.4),
		ShardField.Flight.new(START_A, 1800.0, 0.9),
	]
	_field.configure_flights(
		[[0, 0, KIND.SMASH], [800, 1, KIND.SMASH], [2400, 0, KIND.SMASH]], flights, [ORB_A, ORB_B]
	)
	_field.bounce(0)
	_field.advance(600.0)
	assert_eq(_field.active_count(), 3)
	assert_eq(_field.pool_capacity(), 3)
	_field.configure([[900, 0, KIND.SMASH]], [START_A], [ORB_A], 500.0)
	assert_eq(_field.max_travel_ms, 500.0)
	assert_eq(_field.flight_at(0).hue, ShardField.HUES[KIND.SMASH])
