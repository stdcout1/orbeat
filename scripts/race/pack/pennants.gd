extends FlightConsole

const Rival := preload("res://scripts/race/pack/pack_rival.gd")
const SAFE := Rect2(20, 148, 1240, 440)
const TYPE_SIZE := 17
const KEEP_NAME_DEPTH := 2.0

var named: Rival
var _bodies: Dictionary[Rival, Rect2] = {}
var _flags: Dictionary[Rival, Rect2] = {}
var _rear: Dictionary[Rival, Vector2] = {}
var _core: Rect2
var _seconds := 0.0


func present(
	ms: float, eye: Camera3D, core: Vector3, player_x: float, rivals: Array[Rival]
) -> void:
	_seconds = ms * 0.001
	_flags.clear()
	_bodies.clear()
	_rear.clear()
	var scale_to_hud := size / eye.get_viewport().get_visible_rect().size
	var local := eye.unproject_position(core) * scale_to_hud
	_core = Rect2(local, Vector2.ZERO).grow(85)
	for rival in rivals:
		if rival.position.z > 0.0 and rival.freshness > 0.0:
			_mark_rear(rival, rival.xy.x - player_x)
			continue
		if not rival.visible or eye.is_position_behind(rival.global_position):
			continue
		var center := eye.unproject_position(rival.global_position) * scale_to_hud
		var top := eye.unproject_position(rival.global_position + eye.global_basis.y * 0.32)
		var radius := center.distance_to(top * scale_to_hud)
		if radius >= 9.0 and SAFE.has_point(center) and rival.brightness > 0.26:
			_bodies[rival] = Rect2(center, Vector2.ZERO).grow(radius)
	var previous := named
	named = null
	var name_box := Rect2()
	for rival in _bodies:
		if rival.brightness < 0.5:
			continue
		if named and not _keep_previous_name(rival, previous):
			continue
		var width := HEAD.get_string_size(rival.pilot, HORIZONTAL_ALIGNMENT_LEFT, -1, TYPE_SIZE).x
		var box := _place_flag(rival, Vector2(width + 32, 22))
		if box.has_area():
			name_box = box
			named = rival
	if named:
		_flags[named] = name_box
	for rival in _bodies:
		if rival != named:
			var box := _place_flag(rival, Vector2(24, 16))
			if box.has_area():
				_flags[rival] = box
	queue_redraw()


func _mark_rear(rival: Rival, lateral: float) -> void:
	var direction := Vector2(lateral, clampf(rival.position.z, 0.55, 3.2)).normalized()
	for other in _rear.values():
		if _sector(direction) == _sector(other) or direction.distance_to(other) < 0.26:
			return
	_rear[rival] = direction


func _sector(direction: Vector2) -> float:
	return 0.0 if absf(direction.x) < 0.15 else signf(direction.x)


func _chevron_at(direction: Vector2) -> Vector2:
	var at := _core.get_center() + direction * 148.0
	at.y = minf(at.y, SAFE.end.y)
	return at


func _keep_previous_name(candidate: Rival, previous: Rival) -> bool:
	return (
		candidate == previous
		and absf(candidate.position.z) <= absf(named.position.z) + KEEP_NAME_DEPTH
	)


func _place_flag(rival: Rival, extent: Vector2) -> Rect2:
	var body := _bodies[rival]
	var anchor := body.get_center()
	var left := anchor.x < _core.get_center().x
	for y: float in [body.position.y - 13 - extent.y, body.end.y + 13]:
		for side in [left, not left]:
			var corner := Vector2(anchor.x - extent.x if side else anchor.x, y)
			var box := Rect2(corner, extent)
			var bounds := box.grow(5)
			if SAFE.encloses(bounds) and _clear(bounds, rival):
				return box
	return Rect2()


func _clear(bounds: Rect2, rival: Rival) -> bool:
	if bounds.intersects(_core.grow(9)):
		return false
	for direction in _rear.values():
		if bounds.grow(16).has_point(_chevron_at(direction)):
			return false
	for other in _bodies:
		if other != rival and bounds.intersects(_bodies[other]):
			return false
	for other in _flags:
		if bounds.intersects(_flags[other].grow(6)):
			return false
		if _bodies[other].has_point(_bodies[rival].get_center()):
			return false
	return true


func _draw_chevron(rival: Rival, direction: Vector2) -> void:
	var at := _chevron_at(direction)
	var near := 1.0 - smoothstep(0.0, 16.0, rival.position.z)
	var opacity := rival.freshness * (0.58 + 0.42 * near)
	var wing := direction.orthogonal() * (10.0 + 3.0 * near)
	var tail := at - direction * 5.0
	var tip := at + direction * 4.0
	var points := PackedVector2Array([tail - wing, tip, tail + wing])
	var tint := Color(rival.tint, opacity)
	var colors := PackedColorArray([tint, Color(rival.tint.lerp(ICE, 0.42), opacity), tint])
	draw_polyline(points, Color(INK, 0.85 * opacity), 7.0, true)
	draw_polyline_colors(points, colors, 3.8, true)


func _draw() -> void:
	for rival in _rear:
		_draw_chevron(rival, _rear[rival])
	for rival in _flags:
		var box := _flags[rival]
		var anchor := _bodies[rival].get_center()
		var side := signf(box.get_center().x - anchor.x)
		var wave := sin(3.6 * _seconds + TAU * rival.tint.h)
		var opacity := smoothstep(0.26, 0.75, rival.brightness)
		var thread := Color(rival.tint.lerp(ICE, 0.62 if rival == named else 0.28), opacity)
		var cloth := Color(INK.lerp(rival.tint, 0.15), 0.75 * opacity)
		var mast := Vector2(anchor.x, box.get_center().y)
		var half := box.size.y * 0.5
		var tip := mast + Vector2(side * box.size.x, 1.3 * wave)
		var points := PackedVector2Array(
			[
				mast + Vector2.UP * half,
				tip + Vector2.UP * half,
				tip - Vector2(side * 5, 0),
				tip + Vector2.DOWN * half,
				mast + Vector2.DOWN * half
			]
		)
		var foot := mast + Vector2.DOWN * signf(anchor.y - mast.y) * (half + 12)
		draw_colored_polygon(points, cloth)
		draw_line(mast, foot, thread, 1.3, true)
		draw_line(points[0], points[1], Color(rival.tint, 0.75 * opacity), 1.3, true)
		var icon := mast + Vector2(9 * side, 0)
		draw_circle(icon + Vector2.UP * 2, 2.6, thread, true, -1, true)
		draw_arc(icon + Vector2.DOWN * 5, 3.4, PI, TAU, 12, thread, 2.4, true)
		if rival == named:
			var baseline := box.position + Vector2(18 if side > 0 else 11, 17)
			draw_string(
				HEAD, baseline, rival.pilot, HORIZONTAL_ALIGNMENT_LEFT, -1, TYPE_SIZE, thread
			)
