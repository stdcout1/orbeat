extends TestCase


func test_even_frames_between_irregular_mixer_updates() -> void:
	var frames := FlightFrames.new()
	var last := frames.sample(0, 0)
	for i in range(1, 601):
		var stamp := i * 1000.0 / 60.0
		var song := stamp + (4.0 if i % 2 == 1 else -4.0)
		var view := frames.sample(song, stamp)
		assert_almost_eq(view - last, 1000.0 / 60.0, 0.5)
		assert_true(absf(view - song) < 8.0)
		last = view


func test_judged_approach_tracks_exact_audio_time() -> void:
	var frames := FlightFrames.new()
	var last := -INF
	for i in 500:
		var stamp := 4.0 * i
		var song := floorf(stamp / 9.0) * 9.0
		var view := frames.sample(song, stamp, 1000.0)
		assert_true(view >= last)
		assert_true(absf(view - song) <= 8.0)
		if absf(song - 1000.0) <= RaceCourse.PROXIMITY_MS:
			assert_eq(view, song)
		last = view


func test_held_audio_and_large_frame_gaps_do_not_free_run() -> void:
	var frames := FlightFrames.new()
	assert_eq(frames.sample(-500, 20), -500.0)
	var held := frames.sample(-490, 36)
	assert_true(held > -490.0)
	assert_eq(frames.sample(-490, 60), held)
	assert_eq(frames.sample(-490, 5000), held)
	assert_eq(frames.sample(5200, 10700), 5200.0)
	assert_eq(frames.sample(100, 10716), 100.0)
	assert_eq(frames.sample(113, 4), 113.0)
	assert_eq(frames.sample(140, 4), 132.0)
