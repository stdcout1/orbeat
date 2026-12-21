class_name LaunchPace
extends RefCounted

const BURST_MS := 2000

var duration_ms: int
var taps := 0
var average := 0.0
var peak := 0.0
var peak_ms := 0
var stars := 0.0

var _times: PackedInt64Array
var _window_ms: int


func _init(chart: ChartMap, length_ms: int) -> void:
	duration_ms = maxi(0, length_ms)
	if not chart or duration_ms == 0:
		return
	_times = ChartShards.race_times(chart)
	taps = _times.size()
	# The final WAV sample can round up to the exclusive end of the track.
	if taps and _times[-1] == duration_ms:
		_times[-1] -= 1
	average = 1000.0 * taps / duration_ms
	_window_ms = mini(BURST_MS, duration_ms)
	var first := 0
	for last in taps:
		while _times[last] - _times[first] >= _window_ms:
			first += 1
		var rate := (last - first + 1) * 1000.0 / _window_ms
		if rate > peak:
			peak = rate
			peak_ms = (_times[first] + _times[last] + 1) >> 1
	stars = lerpf(average, peak, 0.3)


func taps_per_second(at_ms: int) -> float:
	if not taps:
		return 0.0
	var start := clampi(at_ms - (_window_ms >> 1), 0, duration_ms - _window_ms)
	var count := _times.bsearch(start + _window_ms) - _times.bsearch(start)
	return 1000.0 * count / _window_ms
