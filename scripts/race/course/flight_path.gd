class_name FlightPath
extends RefCounted

const DEPTH_PER_MS := 0.024
var _phase: float
var _sweep: float


func _init(fingerprint: SongFingerprint) -> void:
	_phase = (fingerprint.seed_value % 1009) * TAU / 1009.0
	_sweep = 8.0 + fingerprint.trip * 6.0


func station(ms: float) -> Transform3D:
	var along := ms * DEPTH_PER_MS
	var bend := along / 88.0 + _phase
	var turn := along / 48.0 - _phase
	var hill := along / 79.0 + 1.7 * _phase
	var x := _sweep * sin(bend) + 2.8 * sin(turn)
	var y := 4.4 * sin(hill)
	var heading := Vector3(
		_sweep / 88 * cos(bend) + 2.8 / 48 * cos(turn), 4.4 / 79 * cos(hill), -1.0
	)
	var bank := 0.040 * sin(bend) + 0.024 * sin(turn)
	var frame := Basis.looking_at(heading).rotated(heading.normalized(), bank)
	return Transform3D(frame, Vector3(x, y, -along))
