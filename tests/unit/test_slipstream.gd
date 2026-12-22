extends TestCase


func test_slipstream_defaults_to_prism_wake_and_time_shear() -> void:
	var sound := OrbitSound.new()
	sound.configure(ChartMap.new(), null, null)
	assert_eq(sound.crash_style, 3)
	assert_eq(sound.skim_style, 3)
	var bank := OrbitVoices.new(0, 0.5, 0)
	assert_true(sound._voices.crash.data == bank.crash.data)
	assert_true(sound._voices.skim.data == bank.skim.data)
	sound.free()
	var shear := bank.crash.data
	assert_true(_has_signal(shear, 175, 183))
	assert_false(_has_signal(shear, 194, 285))


func test_slipstream_replays_the_same_song_and_tracks_root_without_retuning_other_cues() -> void:
	var original := OrbitVoices.new(1, 0.5, 42, 3, 1)
	for style in [3, 4]:
		var bank := OrbitVoices.new(1, 0.5, 42, 3, style)
		assert_true(bank.skim.data == OrbitVoices.new(1, 0.5, 42, 3, style).skim.data)
		assert_true(bank.skim.data != OrbitVoices.new(8, 0.5, 42, 3, style).skim.data)
		assert_true(bank.crash.data == original.crash.data)
		assert_true(bank.fall.data == original.fall.data)
		assert_true(bank.passes.moons[1].data == original.passes.moons[1].data)
		assert_true(bank.fusions[0].data == original.fusions[0].data)
		assert_true(bank.strikes.kick.data == original.strikes.kick.data)


func test_slipstream_stereo_opens_and_closes_on_the_beat_then_recedes() -> void:
	for style in [3, 4]:
		for beat_ms in [300, 800]:
			var skim := OrbitVoices.new(0, beat_ms * 0.001, 0, 3, style).skim
			assert_true(skim.stereo)
			assert_eq(skim.mix_rate, 16000)
			assert_eq(skim.format, AudioStreamWAV.FORMAT_16_BITS)
			var data := skim.data
			assert_eq(data.size(), 3200 * 4)
			assert_eq(data.decode_u32(0), 0)
			assert_eq(data.decode_u32(data.size() - 4), 0)
			var wide := _energy(data, beat_ms / 16.0)
			var center := _energy(data, beat_ms / 8.0)
			assert_true(wide.y > 0.1 * wide.x and wide.y < wide.x)
			assert_true(center.y < 0.1 * wide.y)
			var attack := _energy(data, 5)
			var tail := _energy(data, 125)
			assert_true(tail.x + tail.y < 0.1 * (attack.x + attack.y))


func _has_signal(mono: PackedByteArray, start_ms: int, end_ms: int) -> bool:
	for frame in range(start_ms * 16, end_ms * 16):
		if mono.decode_s16(frame * 2) != 0:
			return true
	return false


func _energy(stereo: PackedByteArray, center_ms: float) -> Vector2:
	var center := roundi(center_ms * 16.0)
	var energy := Vector2.ZERO
	for frame in range(center - 80, center + 80):
		var left := stereo.decode_s16(frame * 4)
		var right := stereo.decode_s16(frame * 4 + 2)
		var mid_side := Vector2(left + right, left - right)
		energy += mid_side * mid_side
	return energy
