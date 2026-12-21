class_name SongClock
extends Node
## Sample zero belongs to the loaded stream. Lead-in and calibration never move chart data.

signal started
signal finished
signal beat(beat_index: int)
signal bar(bar_index: int)

enum State { STOPPED, LEAD_IN, PLAYING, PAUSED }

const BEAT_EPSILON := 1e-9

var player := AudioStreamPlayer.new()
var lead_in_ms := 0.0
var latency_offset_ms := 0.0
var beats_per_bar := 4:
	set(value):
		beats_per_bar = maxi(1, value)
var tempo_source: Object:
	set(value):
		assert(value == null or value.has_method(&"beat_at_ms"))
		tempo_source = value
		_reset_beats(song_ms)
## Optional replacement for the audible, uncalibrated position in ms, negative during lead-in.
var time_provider: Callable
var song_ms := 0.0
var song_beat: float:
	get:
		return tempo_source.beat_at_ms(song_ms) if tempo_source != null else 0.0
var playing: bool:
	get:
		return _state == State.PLAYING or _state == State.LEAD_IN

var _state := State.STOPPED
var _lead_end_ms := 0.0
var _output_latency_s := 0.0
var _phase: PulsePhase
var _web_clock: WebAudioClock
var _next_beat := 0


class ConstantTempo:
	var bpm: float
	var offset_ms: float

	func _init(beats_per_minute: float, beat_zero_ms := 0.0) -> void:
		assert(beats_per_minute > 0.0)
		bpm = beats_per_minute
		offset_ms = beat_zero_ms

	func beat_at_ms(ms: float) -> float:
		return (ms - offset_ms) * bpm / 60000.0


static func audible_ms(position_s: float, since_mix_s: float, output_latency_s: float) -> float:
	return (position_s + since_mix_s - output_latency_s) * 1000.0


func _init() -> void:
	process_priority = -2
	if OS.has_feature("web"):
		player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	add_child(player)
	player.finished.connect(_on_player_finished)


func load_stream(stream: AudioStream) -> void:
	stop()
	player.stream = stream


func play(from_ms := 0.0) -> void:
	if player.stream == null and not time_provider.is_valid():
		return
	_output_latency_s = 0.0 if time_provider.is_valid() else AudioServer.get_output_latency()
	_state = State.PLAYING
	if from_ms == 0.0:
		from_ms = -maxf(lead_in_ms, _output_latency_s * 1000.0)
	seek(from_ms)
	if (
		_state == State.LEAD_IN
		and _output_latency_s > 0.0
		and "--standard-clock" not in OS.get_cmdline_user_args()
	):
		_phase = PulsePhase.prepare(player)
	started.emit()


func pause() -> void:
	if playing:
		_phase = null
		player.stream_paused = true
		_state = State.PAUSED


func resume() -> void:
	if _state != State.PAUSED:
		return
	if player.has_stream_playback():
		player.stream_paused = false
		_state = State.PLAYING
	else:
		_start_at(song_ms - latency_offset_ms)


func stop() -> void:
	_phase = null
	_web_clock = null
	player.stop()
	_state = State.STOPPED
	song_ms = 0.0


func seek(ms: float) -> void:
	_phase = null
	_web_clock = null
	player.stop()
	song_ms = ms + latency_offset_ms
	_reset_beats(ms)
	if playing:
		_start_at(ms)


func _start_at(ms: float) -> void:
	# Queue the first sample one output latency before the end of the silence.
	if ms < -_output_latency_s * 1000.0:
		_state = State.LEAD_IN
		_lead_end_ms = Time.get_ticks_usec() / 1000.0 - ms
		return
	_state = State.PLAYING
	if OS.has_feature("web") and not time_provider.is_valid():
		_web_clock = WebAudioClock.new(AudioServer.get_mix_rate())
	if player.stream != null:
		if (
			_phase != null
			and not _phase.begin(player, "--phase-clock" in OS.get_cmdline_user_args())
		):
			_phase = null
		player.play(maxf(0.0, ms) / 1000.0)


func _read_ms() -> float:
	if time_provider.is_valid():
		return time_provider.call()
	if OS.has_feature("web"):
		# Godot adds baseLatency + outputLatency to the Web ring size once per second.
		_output_latency_s = AudioServer.get_output_latency()
	if _state == State.LEAD_IN:
		return Time.get_ticks_usec() / 1000.0 - _lead_end_ms
	if _web_clock != null:
		var now := Time.get_ticks_usec() / 1000.0
		if _web_clock.draining:
			var last_mix := now - AudioServer.get_time_since_last_mix() * 1000.0
			return _web_clock.tail_ms(last_mix, player.stream.get_length() * 1000.0)
		return _web_clock.sample_ms(player.get_playback_position(), _output_latency_s, now)
	if _phase != null:
		var estimate := _phase.read_ms(player, song_ms - latency_offset_ms)
		if is_finite(estimate):
			return estimate
		_phase = null
	return audible_ms(
		player.get_playback_position(), AudioServer.get_time_since_last_mix(), _output_latency_s
	)


## Read the calibrated clock at event dispatch without emitting beats or moving the frame.
func input_ms() -> float:
	if not playing:
		return song_ms
	var now := _read_ms()
	if _state == State.LEAD_IN and not time_provider.is_valid():
		now = minf(now, -_output_latency_s * 1000.0)
	return maxf(song_ms, now + latency_offset_ms)


func _process(_delta: float) -> void:
	if not playing:
		return
	var position := _read_ms()
	if _state == State.LEAD_IN and position >= -_output_latency_s * 1000.0:
		_start_at(0.0)
		position = _read_ms()
	if (
		_web_clock != null
		and _web_clock.draining
		and position >= player.stream.get_length() * 1000.0
	):
		_finish()
		return
	song_ms = maxf(song_ms, position + latency_offset_ms)
	if tempo_source != null and _state == State.PLAYING:
		_emit_beats(floori(_snap_beat_boundary(song_beat)) + 1)


static func _snap_beat_boundary(value: float) -> float:
	var nearest := roundf(value)
	return nearest if absf(value - nearest) <= BEAT_EPSILON else value


func _emit_beats(end: int) -> void:
	for index in range(_next_beat, end):
		_next_beat = index + 1
		beat.emit(index)
		if index % beats_per_bar == 0:
			bar.emit(floori(float(index) / beats_per_bar))


func _reset_beats(ms: float) -> void:
	if tempo_source != null:
		var position: float = tempo_source.beat_at_ms(maxf(0.0, ms))
		_next_beat = ceili(_snap_beat_boundary(position))


func _on_player_finished() -> void:
	if _web_clock != null:
		_web_clock.draining = true
	else:
		_finish()


func _finish() -> void:
	_phase = null
	_web_clock = null
	_state = State.STOPPED
	song_ms = maxf(song_ms, player.stream.get_length() * 1000.0 + latency_offset_ms)
	if tempo_source != null:
		_emit_beats(ceili(_snap_beat_boundary(song_beat)))
	finished.emit()
