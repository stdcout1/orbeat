extends TestCase

const SONG := preload("res://songs/dawnline/package/audio.wav")
const MIX_RATE := 48000.0
const LATENCY_S := 0.076

var _now_ms := 0.0


func test_start_stream_preserves_lead_in_and_uses_loaded_audio() -> void:
	var stage := SongStage.new()
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(stage)
	var clock := stage.clock
	clock.lead_in_ms = 1200.0
	var tempo := SongClock.ConstantTempo.new(120.0)
	stage.start_stream(SONG, [stage], tempo)
	assert_true(clock.playing)
	assert_eq(clock.song_ms, -1200.0)
	assert_eq(clock.tempo_source, tempo)
	assert_eq(clock.player.stream, SONG)
	assert_eq(clock.player.bus, MusicEnergy.BUS_NAME)
	assert_eq(stage.music_energy.targets, [stage])
	assert_eq(clock.player.playback_type, AudioServer.PLAYBACK_TYPE_DEFAULT)
	stage.free()


func test_input_ms_reads_between_frames_without_advancing_beats() -> void:
	var clock := SongClock.new()
	var beats: Array[int] = []
	clock.beat.connect(beats.append)
	clock.time_provider = func() -> float: return _now_ms
	clock.tempo_source = SongClock.ConstantTempo.new(120.0)
	clock.latency_offset_ms = 3.5
	clock.play()
	_now_ms = 490.0
	clock._process(0.0)
	_now_ms = 498.0
	assert_eq(clock.input_ms(), 501.5)
	assert_eq(clock.song_ms, 493.5)
	assert_eq(beats, [0])
	clock._process(0.0)
	assert_eq(beats, [0, 1])
	_now_ms = 492.0
	assert_eq(clock.input_ms(), 501.5)
	clock.pause()
	_now_ms = 700.0
	assert_eq(clock.input_ms(), 501.5)
	clock.stop()
	assert_eq(clock.input_ms(), 0.0)
	clock.free()


func test_suspended_context_cannot_advance_by_wall_time() -> void:
	var clock := WebAudioClock.new(MIX_RATE)
	var initial := clock.sample_ms(4.0, LATENCY_S, 0.0)
	for i in 600:
		# Losing the browser delay report also cannot advance a stale cursor.
		var held := clock.sample_ms(4.0, LATENCY_S if i < 60 else 0.042, i * 16.0)
		assert_true(absf(held - initial) <= 4.01, "suspended at frame %d" % i)
	var resumed := clock.sample_ms(4.016, LATENCY_S, 9600.0)
	assert_almost_eq(resumed, initial + 16.0, 4.01)


func test_latency_changes_and_background_catch_up_follow_mixed_audio() -> void:
	var clock := WebAudioClock.new(MIX_RATE)
	var first := clock.sample_ms(1.0, 0.042, 0.0)
	var updated := clock.sample_ms(1.05, 0.076, 50.0)
	assert_almost_eq(updated - first, 16.0, 4.01)
	var after_gap := clock.sample_ms(3.05, 0.076, 20050.0)
	assert_almost_eq(after_gap - first, 2016.0, 4.01)


func test_buffered_tail_follows_last_mix_and_stops_at_stream_end() -> void:
	var clock := WebAudioClock.new(MIX_RATE)
	var last := clock.sample_ms(1.0, LATENCY_S, 1500.0)
	assert_eq(clock.sample_ms(0.0, LATENCY_S, 1516.0), last)
	assert_eq(clock.tail_ms(1495.0, 1000.0), last)
	assert_almost_eq(clock.tail_ms(1532.0, 1000.0), last + 32.0)
	assert_eq(clock.tail_ms(1680.0, 1000.0), 1000.0)


func test_long_song_stays_within_one_mix_despite_clock_skew() -> void:
	var clock := WebAudioClock.new(MIX_RATE)
	for i in range(1, 18001):
		var consumed := i * 7 * 128
		var mixed := ceili(consumed / 512.0) * 512
		var cursor := PackedFloat32Array([(mixed + 128) / MIX_RATE])[0]
		var expected := ((consumed - 66) / MIX_RATE - LATENCY_S) * 1000.0
		var ticks := consumed / MIX_RATE * 1001.0
		var estimate := clock.sample_ms(cursor, LATENCY_S, ticks)
		if not is_finite(estimate) or absf(estimate - expected) > 8.05:
			fail("%.3f ms error at %.3f s" % [estimate - expected, cursor])
			return
