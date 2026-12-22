extends FlightConsole

const Rival := preload("res://scripts/race/pack/pack_rival.gd")
const SAFE := Rect2(20, 148, 1240, 440)
const TYPE_SIZE := 20
const KEEP_NAME_DEPTH := 2.0

var named: Rival
var _bodies: Dictionary[Rival, Rect2] = {}
var _flags: Dictionary[Rival, Rect2] = {}
var _core: Rect2
var _seconds := 0.0


func present(ms: float, eye: Camera3D, core: Vector3, rivals: Array[Rival]) -> void:
	_seconds = ms * 0.001
	_flags.clear()
	_bodies.clear()
	var scale_to_hud := size / eye.get_viewport().get_visible_rect().size
	var local := eye.unproject_position(core) * scale_to_hud
	_core = Rect2(local, Vector2.ZERO).grow(85)
	for rival in rivals:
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
		var box := _place_flag(rival, Vector2(width + 42, 26))
		if box.has_area():
			name_box = box
			named = rival
	if named:
		_flags[named] = name_box
	for rival in _bodies:
		if rival != named:
			var box := _place_flag(rival, Vector2(30, 20))
			if box.has_area():
				_flags[rival] = box
	queue_redraw()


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
	for other in _bodies:
		if other != rival and bounds.intersects(_bodies[other]):
			return false
	for other in _flags:
		if bounds.intersects(_flags[other].grow(6)):
			return false
		if _bodies[other].has_point(_bodies[rival].get_center()):
			return false
	return true


func _draw() -> void:
	for rival in _flags:
		var box := _flags[rival]
		var anchor := _bodies[rival].get_center()
		var side := signf(box.get_center().x - anchor.x)
		var wave := sin(7.0 * _seconds + TAU * rival.tint.h)
		var opacity := smoothstep(0.26, 0.75, rival.brightness)
		var cloth := Color(rival.tint.lerp(ICE, 0.44 if rival == named else 0.28), opacity)
		var ink := Color(INK, opacity)
		var mast := Vector2(anchor.x, box.get_center().y)
		var half := box.size.y * 0.5
		var tip := mast + Vector2(side * box.size.x, 2.5 * wave)
		var points := PackedVector2Array(
			[
				mast + Vector2.UP * half,
				tip + Vector2.UP * half,
				tip - Vector2(side * 7, 0),
				tip + Vector2.DOWN * half,
				mast + Vector2.DOWN * half
			]
		)
		var foot := mast + Vector2.DOWN * signf(anchor.y - mast.y) * (half + 12)
		draw_line(mast, foot, ink, 4, true)
		draw_line(mast, foot, cloth, 2, true)
		draw_colored_polygon(points, cloth)
		points.append(points[0])
		draw_polyline(points, ink, 1.8, true)
		var icon := mast + Vector2(11 * side, 0)
		draw_circle(icon + Vector2.UP * 3, 3.3, ink, true, -1, true)
		draw_arc(icon + Vector2.DOWN * 6, 4.2, PI, TAU, 12, ink, 3.6, true)
		if rival == named:
			var baseline := box.position + Vector2(23 if side > 0 else 14, 20)
			draw_string(HEAD, baseline, rival.pilot, HORIZONTAL_ALIGNMENT_LEFT, -1, TYPE_SIZE, ink)
