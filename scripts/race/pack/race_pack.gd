class_name RacePack
extends Node

const Rival := preload("res://scripts/race/pack/pack_rival.gd")
const PackHud := preload("res://scripts/race/pack/pack_hud.gd")
const VISIBLE_LIMIT := 6

var _camera: Camera3D
var _formation: Node3D
var _display: PackHud
var _rivals: Dictionary[int, Rival] = {}
var _order: Array[Rival] = []
var _duration_ms: int
var _id: int
var _last: Dictionary[int, Vector2i] = {}
var _previous: Dictionary[int, Vector2i] = {}


func configure(camera: Camera3D, hud: RaceHud, id: int, seats: Array, duration_ms: int) -> void:
	stop()
	_id = id
	_camera = camera
	_duration_ms = duration_ms
	_formation = Node3D.new()
	camera.get_viewport().add_child(_formation)
	_display = PackHud.new()
	hud.add_child(_display)
	for seat in seats:
		var tint := Color.from_hsv(float(seat.hue) / 360.0, 0.84, 1.0)
		if int(seat.id) == id:
			_display.mine = tint
			continue
		var rival := Rival.new(seat.name, tint)
		_rivals[int(seat.id)] = rival
		_order.append(rival)
		_formation.add_child(rival)


func receive(rows: Array) -> void:
	var common_ms := _duration_ms
	for row: Dictionary in rows:
		if not row.dnf:
			common_ms = mini(common_ms, row.song_ms)
	var comparable := common_ms > 0
	var distances: Dictionary[int, int] = {}
	for row: Dictionary in rows:
		var id := int(row.id)
		var latest := Vector2i(row.song_ms, row.mm)
		var last: Vector2i = _last.get(id, Vector2i.ZERO)
		if latest.x > last.x:
			_previous[id] = last
			_last[id] = latest
		var prior: Vector2i = _previous.get(id, Vector2i.ZERO)
		if not row.dnf and prior.x > common_ms:
			comparable = false
		var mm := float(latest.y)
		if latest.x > common_ms and latest.x > prior.x:
			var fraction := clampf(inverse_lerp(prior.x, latest.x, common_ms), 0.0, 1.0)
			mm = lerpf(prior.y, latest.y, fraction)
		distances[id] = roundi(mm)
		var rival := _rivals.get(id) as Rival
		if rival:
			rival.receive(row)
	for id: int in _rivals:
		var rival := _rivals[id]
		rival.gap_mm = distances[id] - distances[_id] if comparable else 0
		rival.ranked = comparable


func present(ms: float, station: Transform3D, flight: RaceFlight) -> Vector2:
	if not is_instance_valid(_formation) or not is_instance_valid(_display):
		return Vector2.ZERO
	ms = clampf(ms, 0.0, _duration_ms)
	_formation.transform = station
	var eye := station.affine_inverse() * _camera.global_position
	for rival in _order:
		rival.sample(ms, flight)
	_order.sort_custom(
		func(a: Rival, b: Rival) -> bool: return absf(a.position.z) < absf(b.position.z)
	)
	var count := 0
	var wakes := 0
	var field := Vector2.ZERO
	for rival in _order:
		var gap := rival.position.z
		rival.visible = (
			gap <= 0.0
			and count < VISIBLE_LIMIT
			and rival.freshness > 0.0
			and rival.illuminate(ms, eye, flight.xy)
		)
		if rival.visible:
			count += 1
		var rear_wake := rival.freshness > 0.0 and gap > 0.0 and gap < minf(8.0, eye.z)
		if wakes < VISIBLE_LIMIT and (rival.visible or rear_wake):
			wakes += 1
			var offset := rival.xy - flight.xy
			var radius_sq := offset.length_squared() + gap ** 2
			field += offset * (0.86 * rival.freshness / (1.0 + radius_sq))
	_display.present(ms, _duration_ms, flight, _order)
	var core := station * Vector3(flight.xy.x, flight.xy.y, 0.0)
	_display.pennants.present(ms, _camera, core, flight.xy.x, _order)
	return field.limit_length(0.45)


func stop() -> void:
	for visual in [_formation, _display]:
		if is_instance_valid(visual):
			visual.hide()
			visual.queue_free()
	_formation = null
	_display = null
	_last.clear()
	_previous.clear()
	_rivals.clear()
	_order.clear()


func _exit_tree() -> void:
	stop()
