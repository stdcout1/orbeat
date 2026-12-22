extends TestCase

var _sound := OrbitSound.new()


func before_each() -> void:
	(Engine.get_main_loop() as SceneTree).root.add_child(_sound)


func after_each() -> void:
	_sound.free()


func test_skimsound_reuses_one_outcome_player_and_zero_disables_skim() -> void:
	var chart := ChartMap.new()
	_sound.configure(chart, null, null)
	var bank := _sound._voices
	var player := _sound._crash
	_sound.judge("crash", -1, 1)
	assert_eq(player.stream, bank.crash)
	_sound.judge("skim", -1, 1)
	assert_eq(player.stream, bank.skim)
	assert_true(player.playing)
	assert_eq(player.pitch_scale, 1.0)
	assert_eq(player.max_polyphony, 1)
	assert_eq(_sound.get_child_count(), 10)
	_sound.crash_style = 0
	_sound.skim_style = 0
	_sound.configure(chart, null, null)
	assert_eq(_sound._voices.skim, null)
	_sound.judge("skim", -1, 1)
	assert_eq(player.stream, null)
	_sound.judge("crash", -1, 1)
	assert_eq(player.stream, _sound._voices.crash)
	assert_true(bank.crash.data != _sound._voices.crash.data)
	assert_true(bank.passes.glass[0].data == _sound._voices.passes.glass[0].data)


func test_skimsound_selected_cues_have_headroom_and_immediate_attacks() -> void:
	var signatures := {}
	for style in range(1, 4):
		_sound.crash_style = style
		_sound.skim_style = mini(style, 2)
		_sound.configure(ChartMap.new(), null, null)
		var bank := _sound._voices
		var clips := bank.strikes.values() + bank.fusions + [bank.fall, bank.crash, bank.skim]
		for pair in bank.passes.values():
			clips.append_array(pair)
		var bytes := 0
		for clip: AudioStreamWAV in clips:
			bytes += clip.data.size()
		assert_true(bytes < 600 * 1024)
		for cue: AudioStreamWAV in [bank.crash, bank.skim]:
			var data := cue.data
			signatures[hash(data)] = true
			var peak := 0.0
			var power := 0.0
			var attack := roundi(cue.mix_rate * 0.010) * (2 if cue.stereo else 1)
			for i in data.size() >> 1:
				var sample := data.decode_s16(i * 2) / 32768.0
				peak = maxf(peak, absf(sample))
				if i < attack:
					power += sample * sample
			assert_true(peak >= 0.19 and peak <= 0.28)
			assert_true(sqrt(power / attack) > 0.08)
	assert_eq(signatures.size(), 5)
