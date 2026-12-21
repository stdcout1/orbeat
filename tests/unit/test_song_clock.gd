extends TestCase

const SAMPLE_MS := 1000.0 / 48000

var _clock: SongClock
var _now_ms := 0.0
var _beats: Array[int] = []
var _bars: Array[int] = []


class ChangingTempo:
	func beat_at_ms(ms: float) -> float:
		if ms <= 1000.0:
			return ms / 500.0
		return 2.0 + (ms - 1000.0) / 250.0


func before_each() -> void:
	_clock = SongClock.new()
	_clock.time_provider = func() -> float: return _now_ms
	_clock.beat.connect(_beats.append)
	_clock.bar.connect(_bars.append)


func after_each() -> void:
	_clock.free()


func test_constant_tempo_measures_from_beat_zero() -> void:
	var tempo := SongClock.ConstantTempo.new(120.0, 250.0)
	assert_almost_eq(tempo.beat_at_ms(0.0), -0.5)
	assert_almost_eq(tempo.beat_at_ms(250.0), 0.0)
	assert_almost_eq(tempo.beat_at_ms(1375.0), 2.25)


func test_mix_interpolation_subtracts_output_latency_and_adds_calibration() -> void:
	_clock.latency_offset_ms = 12.5
	_clock.play()
	_sample(SongClock.audible_ms(2.0, 0.006, 0.040))
	assert_almost_eq(_clock.song_ms, 1978.5)
	_clock.latency_offset_ms = -8.0
	_sample(2020.0)
	assert_almost_eq(_clock.song_ms, 2012.0)


func test_mix_jitter_cannot_reverse_time_but_an_explicit_seek_can() -> void:
	_clock.play()
	_sample(252.75)
	_sample(248.0)
	assert_almost_eq(_clock.song_ms, 252.75)
	_sample(261.0)
	assert_almost_eq(_clock.song_ms, 261.0)
	_clock.seek(140.0)
	assert_almost_eq(_clock.song_ms, 140.0)
	_sample(142.25)
	assert_almost_eq(_clock.song_ms, 142.25)


func test_lead_in_pauses_and_crosses_sample_zero_once() -> void:
	_clock.lead_in_ms = 1000.0
	_clock.tempo_source = SongClock.ConstantTempo.new(120.0)
	_clock.play()
	assert_true(_clock.playing)
	assert_almost_eq(_clock.song_ms, -1000.0)
	_sample(-375.0)
	assert_almost_eq(_clock.song_beat, -0.75)
	_clock.pause()
	_sample(50.0)
	assert_almost_eq(_clock.song_ms, -375.0)
	_clock.resume()
	_sample(-1.0)
	assert_eq(_beats, [])
	_sample(0.0)
	_sample(2.0)
	assert_eq(_beats, [0])
	assert_eq(_bars, [0])
	assert_almost_eq(_clock.song_ms, 2.0)


func test_late_frames_emit_every_crossed_beat_and_bar_without_duplicates() -> void:
	_clock.tempo_source = SongClock.ConstantTempo.new(120.0)
	_clock.play()
	_sample(2100.0)
	_sample(1980.0)
	_sample(2150.0)
	assert_eq(_beats, [0, 1, 2, 3, 4])
	assert_eq(_bars, [0, 1])
	assert_almost_eq(_clock.song_beat, 4.3)


func test_tempo_changes_and_pickup_beats_use_the_source() -> void:
	_clock.play()
	_sample(500.0)
	assert_eq(_beats, [])
	_clock.tempo_source = ChangingTempo.new()
	_clock.beats_per_bar = 3
	_sample(1312.5)
	assert_almost_eq(_clock.song_beat, 3.25)
	assert_eq(_beats, [1, 2, 3])
	assert_eq(_bars, [1])
	_clock.tempo_source = SongClock.ConstantTempo.new(120.0, 650.0)
	_clock.play()
	_sample(151.0)
	assert_eq(_beats.back(), -1)


func test_seek_skips_old_beats_and_rearms_after_rewinding() -> void:
	_clock.tempo_source = SongClock.ConstantTempo.new(120.0)
	_clock.lead_in_ms = 800.0
	_clock.play(600.0)
	assert_almost_eq(_clock.song_ms, 600.0)
	_sample(1010.0)
	_clock.seek(1950.0)
	_sample(2000.0)
	_clock.pause()
	_clock.seek(250.0)
	_sample(2400.0)
	assert_almost_eq(_clock.song_ms, 250.0)
	_clock.resume()
	_sample(501.0)
	assert_eq(_beats, [2, 4, 1])
	assert_eq(_bars, [1])


func test_seeking_to_each_dawnline_beat_emits_it_once_on_time() -> void:
	var timing := _dawnline_timing()
	if not timing:
		return
	_clock.tempo_source = timing
	_clock.play()
	var late: Array[int] = []
	var missed_or_repeated: Array[int] = []
	var replayed: Array[int] = []
	for index in 288:
		var at := timing.ms_at_beat(index)
		_beats.clear()
		_clock.seek(at)
		_sample(at)
		var on_time := _beats == [index]
		_sample(at + SAMPLE_MS)
		if _beats != [index]:
			missed_or_repeated.append(index)
		elif not on_time:
			late.append(index)

		_beats.clear()
		_clock.seek(at + SAMPLE_MS)
		_sample(at + SAMPLE_MS)
		if not _beats.is_empty():
			replayed.append(index)

	_assert_no_beats(late, "late")
	_assert_no_beats(missed_or_repeated, "missed or repeated")
	_assert_no_beats(replayed, "replayed on seek one sample past the beat")


func test_dawnline_crosses_each_beat_and_bar_once_after_lead_in() -> void:
	var timing := _dawnline_timing()
	if not timing:
		return
	_clock.tempo_source = timing
	_clock.lead_in_ms = 1500.0
	_clock.play()
	_sample(-SAMPLE_MS)
	assert_eq(_beats, [])
	for index in 288:
		var at := timing.ms_at_beat(index)
		_sample(at - SAMPLE_MS)
		assert_true(_clock.song_beat < index, "phase before beat %d" % index)
		assert_eq(_beats.size(), index, "one sample before beat %d" % index)
		_sample(at)
		assert_eq(_beats.size(), index + 1, "at beat %d" % index)
		_sample(at + SAMPLE_MS)
		assert_true(_clock.song_beat > index, "phase after beat %d" % index)
		_sample(at - 37.0)
		assert_eq(_beats.size(), index + 1, "after beat %d and jitter" % index)
		if not failures.is_empty():
			return
	assert_eq(_beats, range(288))
	assert_eq(_bars, range(72))

	_beats.clear()
	_bars.clear()
	_clock.play()
	_sample(timing.ms_at_beat(287))
	assert_eq(_beats, range(288), "jump to last beat")
	assert_eq(_bars, range(72), "jump to last beat")


func test_finish_excludes_the_beat_at_the_stream_end() -> void:
	var stream := AudioStreamWAV.new()
	stream.mix_rate = 48000
	var samples := PackedByteArray()
	samples.resize(stream.mix_rate)
	stream.data = samples
	_clock.tempo_source = SongClock.ConstantTempo.new(120.0)
	for offset in [1e-10, SAMPLE_MS]:
		_beats.clear()
		_clock.latency_offset_ms = offset
		_clock.play()
		_clock.player.stream = stream
		_clock.player.finished.emit()
		_clock.player.stream = null
		assert_eq(_beats, [0, 1] if offset < SAMPLE_MS else [0, 1, 2])


func test_pause_and_stop_do_not_finish_or_restart_the_song() -> void:
	var events: Array[String] = []
	_clock.started.connect(func() -> void: events.append("started"))
	_clock.finished.connect(func() -> void: events.append("finished"))
	_clock.play()
	_sample(87.0)
	_clock.pause()
	assert_false(_clock.playing)
	_sample(500.0)
	assert_almost_eq(_clock.song_ms, 87.0)
	_clock.resume()
	assert_true(_clock.playing)
	_sample(92.0)
	assert_almost_eq(_clock.song_ms, 92.0)
	_clock.stop()
	_clock.resume()
	_sample(600.0)
	assert_false(_clock.playing)
	assert_almost_eq(_clock.song_ms, 0.0)
	assert_eq(events, ["started"])


func _dawnline_timing() -> SongTiming:
	var package := M2mPackage.load("res://songs/dawnline/package") as M2mPackage
	if not package or not package.timing is SongTiming:
		fail("could not load the Dawnline tempo map")
		return null
	assert_eq(package.timing.beats.size(), 288)
	assert_eq(package.timing.downbeats.size(), 72)
	return package.timing


func _assert_no_beats(indices: Array[int], issue: String) -> void:
	if not indices.is_empty():
		fail("%d beats %s, starting with %s" % [indices.size(), issue, indices.slice(0, 4)])


func _sample(ms: float) -> void:
	_now_ms = ms
	_clock._process(0.0)
