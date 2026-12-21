extends TestCase

const SONG := preload("res://songs/dawnline/package/audio.wav")
const PULL_MS := 128.0 / 48.0
const LEAD_MS := -20.0
const QUEUED_PULLS := 3
const MIX_DELAY_MS := 66.0 / 48.0

var _player: AudioStreamPlayer
var _phase: SyntheticPhase


class SyntheticPhase:
	extends PulsePhase
	var current: Snapshot

	func _snapshot(_player: AudioStreamPlayer) -> Snapshot:
		return current


func before_each() -> void:
	_player = AudioStreamPlayer.new()
	_player.stream = SONG
	_phase = SyntheticPhase.new(SONG)
	_phase.current = _sample(0, 0)


func after_each() -> void:
	_player.free()


func test_only_the_stock_pull_is_automatic() -> void:
	assert_false(_phase.begin(_player))
	_phase.current = _sample(0, 0, 256)
	assert_true(_phase.begin(_player))


func test_both_driver_sizes_track_audible_frames_across_late_updates() -> void:
	for pull: int in [128, 256]:
		for offset in range(0, 512, pull):
			var phase := SyntheticPhase.new(SONG)
			phase.current = _sample(0, 0, pull)
			assert_true(phase.begin(_player, true))
			var last := LEAD_MS
			for tick: int in range(1, 65) + [106, 320, 321]:
				var accepted := (tick - 1) * pull - offset
				var mixed := ceili((accepted + pull) / 512.0) * 512
				phase.current = _sample(tick, mixed + 128, pull)
				phase.current.latency_s += (tick % 2) * 0.000001
				var now := phase.read_ms(_player, last)
				if mixed == 0:
					assert_eq(now, last)
				else:
					var expected := (accepted - QUEUED_PULLS * pull) / 48.0 - MIX_DELAY_MS
					assert_true(absf(now - expected) <= 4.01, "%d frames at pull %d" % [pull, tick])
					if tick >= 64:
						assert_almost_eq(now, expected, 0.003)
				last = now


func test_float32_cursor_keeps_tracking_past_four_minutes() -> void:
	_phase.current = _sample(0, 0, 256)
	assert_true(_phase.begin(_player))
	var last := LEAD_MS
	for start: int in [255, 511, 1023]:
		var first := floori(start * 48000.0 / 256)
		for tick in range(first, first + 400):
			var mixed := ceili(tick / 2.0) * 512
			_phase.current = _sample(tick, mixed + 128, 256)
			_phase.current.position_s = PackedFloat32Array([_phase.current.position_s])[0]
			last = _phase.read_ms(_player, last)
			var expected := (tick - 1 - QUEUED_PULLS) * 256 / 48.0 - MIX_DELAY_MS
			if not is_finite(last) or absf(last - expected) > 5.0:
				fail("lost phase at %.3f s" % _phase.current.position_s)
				return
	_phase.current.position_s += 0.001
	assert_true(is_nan(_phase.read_ms(_player, last)))


func test_snapshot_between_last_write_and_next_prefetch() -> void:
	for pull: int in [128, 256]:
		var phase := SyntheticPhase.new(SONG)
		phase.current = _sample(0, 0, pull)
		assert_true(phase.begin(_player, true))
		var last := LEAD_MS
		for tick in range(1, 18):
			var submitted := (tick - 1) * pull
			var mixed := ceili((submitted + pull) / 512.0) * 512
			if tick == 17:
				mixed = submitted
			phase.current = _sample(tick, mixed + 128, pull)
			last = phase.read_ms(_player, last)
		var expected := (16 - QUEUED_PULLS) * pull / 48.0 - MIX_DELAY_MS
		assert_true(absf(last - expected) <= 2.68, "%d frames in flight" % pull)


func test_queue_drop_between_consistent_mixer_ticks() -> void:
	for pull: int in [128, 256]:
		var phase := SyntheticPhase.new(SONG)
		phase.current = _sample(0, 0, pull)
		assert_true(phase.begin(_player, true))
		var last := LEAD_MS
		for tick in range(1, 17):
			var submitted := (tick - 1) * pull
			var mixed := ceili((submitted + pull) / 512.0) * 512
			phase.current = _sample(tick, mixed + 128, pull)
			if tick == 16:
				phase.current.latency_s -= 0.006
			last = phase.read_ms(_player, last)
		var expected := (15 - QUEUED_PULLS) * pull / 48.0 - MIX_DELAY_MS + 6.0
		assert_true(absf(last - expected) < 4.0, "%d-frame driver" % pull)


func test_prime_alone_does_not_end_the_lead() -> void:
	assert_true(_phase.begin(_player, true))
	for pull in 4:
		assert_eq(_read(pull, 128), LEAD_MS)


func test_first_frame_can_already_be_past_song_zero() -> void:
	assert_true(_phase.begin(_player, true))
	var expected := (13 - 1 - QUEUED_PULLS) * PULL_MS - MIX_DELAY_MS
	assert_true(absf(_read(13, 2176) - expected) <= 4.01)


func test_invalid_latency_or_changed_period_requests_fallback() -> void:
	for latency in [NAN, INF, 0.0, -0.01, 0.5]:
		var phase := SyntheticPhase.new(SONG)
		phase.current = _sample(0, 0)
		assert_true(phase.begin(_player, true))
		phase.current = _sample(4, 640)
		assert_true(is_finite(phase.read_ms(_player, LEAD_MS)))
		phase.current = _sample(5, 1152)
		phase.current.latency_s = latency
		assert_true(is_nan(phase.read_ms(_player, LEAD_MS)))
	assert_true(_phase.begin(_player, true))
	_phase.current = _sample(2, 640, 256)
	assert_true(is_nan(_phase.read_ms(_player, LEAD_MS)))


func test_stall_and_two_queue_corrections_do_not_accumulate_phase_error() -> void:
	_phase.current = _sample(0, 0, 256)
	assert_true(_phase.begin(_player))
	var last := LEAD_MS
	for tick in range(1, 66):
		var mixed := ceili(tick / 2.0) * 512
		_phase.current = _sample(tick, mixed + 128, 256)
		_phase.current.latency_s = 0.0072
		_phase.current.age_s = 0.0004
		_phase.current.until_s -= _phase.current.age_s
		last = _phase.read_ms(_player, last)
	var start := _phase.current.ticks_us
	var sent := 64 * 256
	last = _check_recovery(last, sent, start + 8400, 8800, 7200, 0)
	last = _check_recovery(last, sent + 512, start + 16850, 3700, 1000, 1000)
	_check_recovery(last, sent + 1024, start + 25150, 1000, 9200, 9200)


func test_queue_correction_stays_within_the_mixed_block() -> void:
	assert_true(_phase.begin(_player, true))
	for pull in range(1, 5):
		_read(pull, 640)
	_phase.current = _sample(5, 1152)
	_phase.current.latency_s = 5.25 * PULL_MS / 1000.0
	var now := _phase.read_ms(_player, LEAD_MS)
	assert_true(absf(now - (-1.25 * PULL_MS - MIX_DELAY_MS)) <= 3 * PULL_MS)
	var residual := _read(8, 1152) - (4 * PULL_MS - MIX_DELAY_MS)
	assert_true(absf(residual) <= 0.67)
	assert_almost_eq(_read(12, 1664) - (8 * PULL_MS - MIX_DELAY_MS), residual * 0.5, 0.002)


func test_wrong_driver_period_and_missing_queue_decline_launch() -> void:
	for frames in [0, 64, 96, 160, 512]:
		_phase.current.until_s = frames / 48000.0
		assert_false(_phase.begin(_player, true))
	_phase.current = _sample(0, 0)
	_phase.current.latency_s = 0.0
	assert_false(_phase.begin(_player, true))


func test_zero_partial_or_rewound_cursor_requests_fallback() -> void:
	assert_true(_phase.begin(_player, true))
	assert_true(is_finite(_read(1, 640)))
	for cursor in [0, 128, 768]:
		assert_true(is_nan(_read(2, cursor)))


func test_steady_latency_does_not_disable_a_moving_cursor() -> void:
	for pull: int in [128, 256]:
		var phase := SyntheticPhase.new(SONG)
		phase.current = _sample(0, 0, pull)
		assert_true(phase.begin(_player, true))
		var last := LEAD_MS
		for tick in range(1, 161):
			var mixed := ceili(tick * pull / 512.0) * 512
			phase.current = _sample(tick, mixed + 128, pull)
			if tick <= 128:
				phase.current.latency_s = 0.000012
			var now := phase.read_ms(_player, last)
			if not is_finite(now):
				fail("stopped tracking %d-frame pulls at tick %d" % [pull, tick])
				break
			last = now
		var expected := (159 - QUEUED_PULLS) * pull / 48.0 - MIX_DELAY_MS
		assert_almost_eq(last, expected, 1000.0 / SONG.mix_rate)


func test_stalled_cursor_declines_even_when_driver_times_keep_changing() -> void:
	assert_true(_phase.begin(_player, true))
	assert_true(is_finite(_read(4, 640)))
	for tick in range(5, 43):
		_phase.current = _sample(tick, 640)
		_phase.current.latency_s += (tick % 2) * 0.000001
		if is_nan(_phase.read_ms(_player, LEAD_MS)):
			return
	fail("no mixer progress for 100 ms")


func test_stale_mix_or_impossible_cursor_declines_estimation() -> void:
	assert_true(_phase.begin(_player, true))
	_phase.current = _sample(1, 640)
	_phase.current.age_s = 0.2
	_phase.current.until_s -= 0.2
	assert_true(is_nan(_phase.read_ms(_player, LEAD_MS)))
	_phase.current = _sample(0, 0)
	assert_true(_phase.begin(_player, true))
	assert_true(is_nan(_read(1, 128 + 512 * 6)))


func test_changed_pitch_requests_fallback() -> void:
	assert_true(_phase.begin(_player, true))
	_player.pitch_scale = 0.5
	assert_true(is_nan(_read(1, 640)))


func _check_recovery(
	last: float, sent: int, ticks: int, age_us: int, cached_us: int, delay_us: int
) -> float:
	_phase.current = _sample(0, sent + 512 + 128, 256)
	_phase.current.ticks_us = ticks
	_phase.current.age_s = age_us / 1000000.0
	_phase.current.until_s -= _phase.current.age_s
	_phase.current.latency_s = cached_us / 1000000.0
	var now := _phase.read_ms(_player, last)
	var expected := sent / 48.0 - MIX_DELAY_MS - delay_us / 1000.0
	assert_true(absf(now - expected) < 5.0, "after stall: %f ms" % (now - expected))
	return now


func _read(pulls: int, cursor_frames: int) -> float:
	_phase.current = _sample(pulls, cursor_frames)
	return _phase.read_ms(_player, LEAD_MS)


func _sample(pulls: int, cursor_frames: int, frames := 128) -> PulsePhase.Snapshot:
	var sample := PulsePhase.Snapshot.new()
	sample.ticks_us = roundi(pulls * frames * 1000.0 / 48.0)
	sample.position_s = cursor_frames / 48000.0
	sample.until_s = frames / 48000.0
	sample.latency_s = QUEUED_PULLS * sample.until_s
	return sample
