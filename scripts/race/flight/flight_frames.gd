class_name FlightFrames
extends RefCounted

const LIMIT_MS := 8.0
const ALIGN_MS := 160.0
const APPROACH_MS := RaceCourse.PROXIMITY_MS + ALIGN_MS

var _stamp := -INF
var _view := -INF
var _song := -INF


func sample(song: float, stamp: float, crossing := INF) -> float:
	var step := stamp - _stamp
	_stamp = stamp
	if song == _song:
		return _view
	if step < 0.0 or step >= ALIGN_MS or song < _song:
		_view = song
	else:
		var distance := absf(crossing - song)
		var limit := LIMIT_MS * smoothstep(RaceCourse.PROXIMITY_MS, APPROACH_MS, distance)
		var expected := lerpf(_view + step, song, step / ALIGN_MS)
		_view = clampf(maxf(_view, expected), song - limit, song + limit)
	_song = song
	return _view
