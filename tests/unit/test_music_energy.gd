extends TestCase

var _music := MusicEnergy.new()
var _had_music_bus := AudioServer.get_bus_index(MusicEnergy.BUS_NAME) != -1


class Target:
	extends Node
	var energy := 0.5


func after_each() -> void:
	_music.free()
	var bus := AudioServer.get_bus_index(MusicEnergy.BUS_NAME)
	if not _had_music_bus and bus > 0:
		AudioServer.remove_bus(bus)


func test_targets_rest_at_point_three_and_reach_one_at_peaks() -> void:
	var first := Target.new()
	var second := Target.new()
	var other := Node.new()
	_music.targets = [first, other, second]
	_music.update_bands(Vector3.ZERO, 1.0)
	assert_almost_eq(_music.energy, 0.0)
	assert_almost_eq(first.energy, 0.3)
	assert_almost_eq(second.energy, 0.3)
	other.free()
	_music.update_bands(Vector3.ONE, 1.0)
	assert_almost_eq(_music.energy, 1.0)
	assert_almost_eq(first.energy, 1.0)
	assert_almost_eq(second.energy, 1.0)
	first.free()
	second.free()


func test_each_frequency_band_contributes_to_the_envelope() -> void:
	_music.update_bands(Vector3(0.1, 0, 0), 1.0)
	assert_true(_music.low > 0.0 and _music.low < 1.0)
	assert_almost_eq(_music.mid, 0.0)
	assert_almost_eq(_music.high, 0.0)
	var first := _music.energy
	_music.update_bands(Vector3(0.1, 0.08, 0), 1.0)
	assert_true(_music.mid > 0.0 and _music.mid < 1.0)
	assert_true(_music.energy > first)
	var second := _music.energy
	_music.update_bands(Vector3(0.1, 0.08, 0.025), 1.0)
	assert_true(_music.high > 0.0 and _music.high < 1.0)
	assert_true(_music.energy > second)


func test_attack_is_faster_than_release_and_silence_decays_to_rest() -> void:
	_music.update_bands(Vector3.ONE, 0.04)
	var peak := _music.energy
	assert_true(peak > 0.65 and peak < 1.0)
	_music.update_bands(Vector3.ZERO, 0.04)
	assert_true(_music.energy > 0.75 * peak and _music.energy < peak)
	_music.update_bands(Vector3.ZERO, 2.0)
	assert_almost_eq(_music.energy, 0.0)


func test_envelopes_are_independent_of_frame_rate() -> void:
	var fast := MusicEnergy.new()
	for levels in [Vector3.ONE, Vector3.ZERO]:
		_music.update_bands(levels, 0.05)
		for frame in 5:
			fast.update_bands(levels, 0.01)
		assert_almost_eq(fast.energy, _music.energy)
	fast.free()


func test_beat_gives_a_short_kick_without_clipping_the_target() -> void:
	var target := Target.new()
	_music.targets = [target]
	_music.pulse(0)
	_music.update_bands(Vector3.ZERO, 0.016)
	assert_true(target.energy > 0.4)
	_music.update_bands(Vector3.ZERO, 0.3)
	assert_almost_eq(target.energy, 0.3, 0.01)
	_music.update_bands(Vector3.ONE, 0.4)
	_music.pulse(1)
	_music.update_bands(Vector3.ONE, 0.016)
	assert_almost_eq(target.energy, 1.0)
	assert_true(_music.energy <= 1.0)
	target.free()


func test_stage_routes_the_stream_and_beat_pulses_to_typed_targets() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var stream := AudioStreamWAV.new()
	stream.take_over_path("res://test_song_stage.wav")
	var targets: Array[Target] = [Target.new()]
	var stage := SongStage.new()
	tree.root.add_child(stage)
	stage.clock.lead_in_ms = 500.0
	stage.start(stream.resource_path, targets, SongClock.ConstantTempo.new(120.0))
	assert_true(stage.clock.playing)
	assert_eq(stage.clock.player.stream, stream)
	assert_eq(stage.clock.player.bus, MusicEnergy.BUS_NAME)
	assert_almost_eq(stage.clock.song_beat, -1.0)
	stage.music_energy.update_bands(Vector3.ZERO, 0.016)
	assert_almost_eq(targets[0].energy, 0.3)
	stage.clock.beat.emit(0)
	stage.music_energy.update_bands(Vector3.ZERO, 0.016)
	assert_true(targets[0].energy > 0.4)
	stage.free()
	targets[0].free()


func test_analyzer_is_shared_on_a_dedicated_music_bus() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var master_effects := AudioServer.get_bus_effect_count(0)
	tree.root.add_child(_music)
	var bus := AudioServer.get_bus_index(MusicEnergy.BUS_NAME)
	assert_true(bus > 0)
	var second := MusicEnergy.new()
	tree.root.add_child(second)
	assert_eq(AudioServer.get_bus_effect_count(bus), 1)
	assert_true(AudioServer.get_bus_effect(bus, 0) is AudioEffectSpectrumAnalyzer)
	assert_eq(AudioServer.get_bus_effect_count(0), master_effects)
	second.free()
