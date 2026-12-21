class_name WebAudioClock
extends RefCounted
## Estimate the audible position of a Godot 4.7.2 Web stream, not a Web Audio sample.

const MIX_FRAMES := 512
const QUANTUM_FRAMES := 128
const LOOKAHEAD_FRAMES := 64
const RESAMPLER_FRAMES := 128
const CUBIC_DELAY_FRAMES := 2
const SMOOTH_MS := 100.0

var draining := false

var _half_range_ms: float
var _prefetch_ms: float
var _cursor_s := NAN
var _latest_ms := 0.0
var _last_ms := NAN
var _last_ticks_ms := 0.0


func _init(mix_rate: float) -> void:
	# A 128-frame worklet pull can leave 0, 128, 256 or 384 frames in Godot's mixer.
	_half_range_ms = (MIX_FRAMES - QUANTUM_FRAMES) * 500.0 / mix_rate
	_prefetch_ms = (LOOKAHEAD_FRAMES + RESAMPLER_FRAMES + CUBIC_DELAY_FRAMES) * 1000.0 / mix_rate


func sample_ms(cursor_s: float, latency_s: float, ticks_ms: float) -> float:
	# The playback can disappear one process callback before player.finished.
	if cursor_s == 0.0 and is_finite(_last_ms):
		return _last_ms
	# The driver reports the worklet ring plus the browser's current latency estimate.
	# Never add an unbounded get_time_since_last_mix(): AudioContext may be suspended.
	if cursor_s != _cursor_s:
		_cursor_s = cursor_s
		_latest_ms = (cursor_s - latency_s) * 1000.0 - _prefetch_ms
	var center := _latest_ms - _half_range_ms
	var elapsed := ticks_ms - _last_ticks_ms
	_last_ticks_ms = ticks_ms
	if is_nan(_last_ms) or elapsed < 0.0 or elapsed > SMOOTH_MS:
		_last_ms = center
	else:
		var projected := _last_ms + elapsed
		var smoothed := lerpf(projected, center, elapsed / SMOOTH_MS)
		_last_ms = clampf(smoothed, center - _half_range_ms, _latest_ms)
	return _last_ms


## The player finishes at mix time. Follow driver pulls until the final buffered audio drains.
func tail_ms(last_mix_ms: float, end_ms: float) -> float:
	if is_nan(_last_ms):
		return end_ms
	return minf(end_ms, _last_ms + maxf(0.0, last_mix_ms - _last_ticks_ms))
