class_name PulsePhase
extends RefCounted

const RATE := 48000
const MIX := 512
const STOCK_PULL := 256
const RESAMPLER_PRIME := 128
const MIX_LOOKAHEAD := 64
const CUBIC_DELAY := 2
const MAX_QUEUE_S := 0.1
const MAX_CURSOR_STALL_US := 100000

var _wav: AudioStreamWAV
var _prime: int
var _last: Snapshot
var _mixed := 0
var _pull: int
var _position_ms := NAN
var _last_progress_us: int
var _last_disagreed := false


class Snapshot:
	var ticks_us: int
	var position_s: float
	var age_s: float
	var until_s: float
	var latency_s: float

	func pull_size() -> int:
		var frames := (age_s + until_s) * RATE
		if absf(frames - 128) < 4:
			return 128
		if absf(frames - STOCK_PULL) < 4:
			return STOCK_PULL
		return 0

	func mixed_frames(prime: int) -> int:
		var frames := roundi(position_s * RATE) - prime
		if frames % MIX == 0:
			return frames
		# AudioStreamPlayer returns float32 seconds, losing single-frame precision after 256 s.
		var aligned := snappedi(frames, MIX)
		var encoded := PackedFloat32Array([float(aligned + prime) / RATE])
		return aligned if encoded[0] == position_s else -1

	func valid() -> bool:
		return (
			age_s >= 0.0
			and age_s < MAX_QUEUE_S
			and is_finite(position_s)
			and latency_s > 0.0
			and latency_s < MAX_QUEUE_S
		)


static func prepare(player: AudioStreamPlayer) -> PulsePhase:
	var version := Engine.get_version_info()
	var wav := player.stream as AudioStreamWAV
	if (
		version.major != 4
		or version.minor != 7
		or version.patch != 2
		or OS.get_name() != "Linux"
		or AudioServer.get_driver_name() != "PulseAudio"
		or AudioServer.get_mix_rate() != RATE
		or not wav
		or not wav.resource_path.match("res://songs/*/package/audio.wav")
		or wav.mix_rate != RATE
		or wav.loop_mode != AudioStreamWAV.LOOP_DISABLED
		or wav.format != AudioStreamWAV.FORMAT_QOA
		or not wav.stereo
	):
		return null
	return PulsePhase.new(wav)


func _init(wav: AudioStreamWAV) -> void:
	_wav = wav
	var cursor := wav.instantiate_playback()
	if cursor == null:
		return
	cursor.start(0.0)
	_prime = roundi(cursor.get_playback_position() * RATE)
	cursor.stop()


func begin(player: AudioStreamPlayer, allow_128_frames := false) -> bool:
	_last = _snapshot(player)
	_pull = _last.pull_size()
	if _pull != STOCK_PULL and not (allow_128_frames and _pull == 128):
		return false
	_last_progress_us = _last.ticks_us
	return _prime == RESAMPLER_PRIME and _last.valid() and _last.position_s == 0.0


func read_ms(player: AudioStreamPlayer, hold_ms: float) -> float:
	if (
		player.stream != _wav
		or player.stream_paused
		or player.pitch_scale != 1.0
		or AudioServer.playback_speed_scale != 1.0
	):
		return NAN
	var previous := _last
	_last = _snapshot(player)
	if not _last.valid() or _last.pull_size() != _pull or _last.ticks_us < previous.ticks_us:
		return NAN
	var elapsed_s := (_last.ticks_us - previous.ticks_us) / 1000000.0
	var mixed := _last.mixed_frames(_prime)
	if mixed < _mixed or mixed - _mixed > elapsed_s * RATE + 2 * MIX:
		return NAN
	if mixed > _mixed:
		_last_progress_us = _last.ticks_us
	elif _last.ticks_us - _last_progress_us >= MAX_CURSOR_STALL_US:
		return NAN
	if mixed == 0:
		return hold_ms

	_mixed = mixed
	var endpoint := (float(mixed - MIX_LOOKAHEAD - CUBIC_DELAY) / RATE - _last.latency_s) * 1000.0
	var earliest := endpoint - MIX * 1000.0 / RATE
	var prefetched := endpoint - _pull * 1000.0 / RATE
	var midpoint := (earliest + prefetched) * 0.5
	var projected := _project_ms(previous, elapsed_s, midpoint)
	_position_ms = clampf(projected, earliest, endpoint)
	# Pulse releases its lock between a write and the next prefetch. Both can be valid.
	if _position_ms > prefetched:
		_position_ms = (_position_ms + prefetched) * 0.5
	return _position_ms


func _project_ms(previous: Snapshot, elapsed_s: float, midpoint: float) -> float:
	if is_nan(_position_ms):
		return midpoint
	var period := float(_pull) / RATE
	var mix_interval := elapsed_s + previous.age_s - _last.age_s
	var pulled := roundf(mix_interval / period) * period
	var by_driver := pulled + previous.latency_s - _last.latency_s
	var consecutive := _last_disagreed
	_last_disagreed = absf(by_driver - elapsed_s) > period * 0.5
	if not _last_disagreed:
		return _position_ms + elapsed_s * 1000.0
	var corrected := _position_ms + lerpf(by_driver, elapsed_s, 0.5) * 1000.0
	if consecutive and _pull == STOCK_PULL:
		return lerpf(corrected, midpoint, 0.5)
	return corrected


func _snapshot(player: AudioStreamPlayer) -> Snapshot:
	var now := Snapshot.new()
	AudioServer.lock()
	now.ticks_us = Time.get_ticks_usec()
	now.position_s = player.get_playback_position()
	now.age_s = AudioServer.get_time_since_last_mix()
	now.until_s = AudioServer.get_time_to_next_mix()
	now.latency_s = AudioServer.get_output_latency()
	AudioServer.unlock()
	return now
