extends TestCase

var _sound := OrbitSound.new()
var _tree := Engine.get_main_loop() as SceneTree
var _bus_count := AudioServer.bus_count


func before_each() -> void:
	_tree.root.add_child(_sound)


func after_each() -> void:
	_sound.free()
	assert_eq(AudioServer.bus_count, _bus_count)


func test_orbit_sound_cold_bank_and_polyphony_are_bounded_on_maximum_chart() -> void:
	var chart := ChartMap.new()
	chart.notes.resize(ChartMap.MAX_NOTES)
	chart.notes.fill(_note(0, "kick", 57.0))
	var start := Time.get_ticks_usec()
	_sound.configure(chart, null, null)
	var elapsed_ms := (Time.get_ticks_usec() - start) / 1000.0
	var voices := _sound._voices
	var clips := voices.strikes.values() + voices.fusions + [voices.fall, voices.crash, voices.skim]
	for pair in voices.passes.values():
		clips.append_array(pair)
	var bytes := 0
	for wav: AudioStreamWAV in clips:
		bytes += wav.data.size()
	print("OrbitSound cold bank: %.2f ms, %d bytes PCM" % [elapsed_ms, bytes])
	assert_true(bytes < 600 * 1024)
	assert_true(elapsed_ms < 1000.0)
	for i in 100:
		_sound.judge("perfect", 0, 1 + i % 3)
		_sound.judge("miss", 0, 3)
		_sound.judge("stray", -1, 1)
		_sound.judge("crash", -1, 1)
		_sound.judge("skim", -1, 1)
		_sound.sweep("tide", -1.0, 0.5)
	assert_eq(_sound._voices, voices)
	assert_eq(_sound.get_child_count(), 10)
	assert_false(_sound.is_processing())
	for player: AudioStreamPlayer in _sound.get_children():
		assert_eq(player.max_polyphony, 1)
		assert_eq(player.playback_type, AudioServer.PLAYBACK_TYPE_STREAM)
		assert_eq(player.bus, &"Master")
		assert_true(player.stream in clips)
	_sound.configure(ChartMap.new(), null, null)
	for player: AudioStreamPlayer in _sound.get_children():
		assert_false(player.playing)
		assert_eq(player.stream, null)


func test_orbit_sound_unpitched_fallback_replays_seed_and_responds_to_tempo() -> void:
	var world := SongWorld.new()
	world.fingerprint = SongFingerprint.new()
	world.fingerprint.seed_value = 5
	var chart := ChartMap.new()
	var anchors := [{"beat": [0, 0, 1], "sample": 0}, {"beat": [1, 0, 1], "sample": 16000}]
	var doc := {
		"tempo": {"anchors": anchors, "time_signatures": []}, "beats": [], "timing_points": []
	}
	var fast := SongTiming.parse(doc, 48000, "test") as SongTiming
	_sound.configure(chart, world, fast)
	var first := _sound._voices.strikes.kick.data
	_sound.configure(chart, world, fast)
	assert_true(first == _sound._voices.strikes.kick.data)
	_sound.configure(chart, world, null)
	assert_true(first != _sound._voices.strikes.kick.data)
	world.fingerprint.seed_value += 1
	_sound.configure(chart, world, fast)
	assert_true(first != _sound._voices.strikes.kick.data)
	assert_eq(_sound._root, 6)


func test_orbit_sound_follows_instrument_pitch_and_bass_under_unpitched_drums() -> void:
	var chart := ChartMap.new()
	chart.notes = [_note(0, "kick"), _note(500, "snare"), _note(1000, "guitar", 69)]
	var world := SongWorld.new()
	var bass := ChartMap.new()
	bass.notes = [_note(10, "bass", 33), _note(490, "bass", 40)]
	world.tracks["bass"] = bass
	_sound.configure(chart, world, null)
	for note in chart.notes:
		_sound.judge("perfect", note.time_ms, 1)
	var strikes := _sound._strikes
	assert_eq(strikes[0].stream, _sound._voices.strikes.kick)
	assert_eq(strikes[1].stream, _sound._voices.strikes.snare)
	assert_eq(strikes[2].stream, _sound._voices.strikes.guitar)
	assert_almost_eq(strikes[1].pitch_scale / strikes[0].pitch_scale, pow(2.0, 7.0 / 12.0))
	assert_almost_eq(strikes[2].pitch_scale, strikes[0].pitch_scale)


func test_orbit_sound_mass_adds_partials_hit_is_drier_and_errors_fall_away() -> void:
	_sound.configure(ChartMap.new(), null, null)
	var signatures := {}
	for mass in [1, 2, 3]:
		_sound.judge("perfect", 0, mass)
		var player := _sound._fusions[mass - 1]
		var wav := player.stream as AudioStreamWAV
		signatures[hash(wav.data)] = true
		assert_almost_eq(wav.get_length() / player.pitch_scale, 0.180, 0.012)
	assert_eq(signatures.size(), 3)
	_sound.judge("hit", 0, 1)
	assert_true(_sound._strikes[0].volume_linear < _sound._strikes[1].volume_linear)
	assert_true(_sound._fusions[0].volume_linear < _sound._strikes[0].volume_linear)
	_sound.judge("miss", 0, 1)
	var miss := _sound._glance.pitch_scale
	_sound.judge("stray", -1, 1)
	assert_true(_sound._glance.pitch_scale > miss)
	_sound.judge("crash", -1, 1)
	assert_true(_sound._crash.stream != _sound._glance.stream)


func test_orbit_sound_passages_crest_at_crossing_and_keep_time_at_speed() -> void:
	_sound.configure(ChartMap.new(), null, null)
	var signatures := {}
	for body in ["stone", "tide", "moons", "glass", "slit", "iris", "exit"]:
		_sound.sweep(body, -1.0, 0.0)
		var wav := _sound._left.stream as AudioStreamWAV
		signatures[hash(wav.data)] = true
		var slow := _sound._left.volume_linear
		assert_true(slow > _sound._right.volume_linear)
		assert_almost_eq(_sound._left.pitch_scale, 1.0)
		var crest := _power(wav, 330)
		assert_true(crest > 4.0 * _power(wav, 120), body)
		assert_true(crest > 4.0 * _power(wav, 560), body)
		_sound.sweep(body, 1.0, 1.0)
		assert_true(_sound._right.volume_linear > slow)
		assert_almost_eq(_sound._right.pitch_scale, 1.0)
	assert_eq(signatures.size(), 7)


func test_orbit_sound_real_mixer_press_flyby_and_idempotent_quiet_stop() -> void:
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 1.0
	AudioServer.add_bus()
	AudioServer.set_bus_name(_bus_count, "OrbitTest")
	AudioServer.add_bus_effect(_bus_count, capture)
	for player: AudioStreamPlayer in _sound.get_children():
		player.bus = &"OrbitTest"
	_sound.configure(ChartMap.new(), null, null)
	capture.clear_buffer()
	_sound.judge("perfect", 0, 2)
	var press := await _capture(capture, 0.25)
	assert_true(_peak(press).x > 0.04)
	_sound.sweep("stone", -1.0, 1.0)
	var approach := await _capture(capture, 0.33)
	var peak := _peak(approach)
	assert_true(peak.x > 0.02 and peak.x > peak.y * 1.25)
	_sound.judge("crash", -1, 1)
	_sound.stop()
	_sound.stop()
	var stopped := await _capture(capture, 0.25)
	assert_true(_peak(stopped.slice(-4096)).length() < 0.00001)
	AudioServer.remove_bus(_bus_count)


func _capture(capture: AudioEffectCapture, seconds: float) -> PackedVector2Array:
	var end := Time.get_ticks_msec() + 2500
	var frames := ceili(seconds * AudioServer.get_mix_rate())
	while capture.get_frames_available() < frames and Time.get_ticks_msec() < end:
		await _tree.process_frame
	assert_true(capture.get_frames_available() >= frames, "no mixer frames")
	return capture.get_buffer(capture.get_frames_available())


func _peak(pcm: PackedVector2Array) -> Vector2:
	var peak := Vector2.ZERO
	for frame in pcm:
		peak = peak.max(frame.abs())
	return peak


func _power(wav: AudioStreamWAV, ms: int) -> float:
	var data := wav.data
	var total := 0.0
	var center := roundi(ms * 0.001 * wav.mix_rate)
	for i in range(center - 250, center + 250):
		total += data.decode_s16(4 * i) ** 2 + data.decode_s16(4 * i + 2) ** 2
	return total


func _note(ms: int, piece: String, pitch := NAN) -> ChartNote:
	var note := ChartNote.new()
	note.time_ms = ms
	note.piece = piece
	note.pitch = pitch
	return note
