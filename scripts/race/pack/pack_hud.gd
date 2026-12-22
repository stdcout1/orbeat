extends FlightConsole

const Rival := preload("res://scripts/race/pack/pack_rival.gd")
const START := Vector2(1008, 76)
const SPAN := 230.0

var pennants := preload("res://scripts/race/pack/pennants.gd").new()
var mine: Color
var place := 1
var tied := false
var dropped := 0
var nearest: Rival
var horizon_m := 0.0
var _total := 0
var _waiting := 0
var _distance_m := 0.0
var _pilots: Array[Rival] = []


func _ready() -> void:
	super()
	add_child(pennants)
	hide()


func present(ms: float, duration_ms: int, flight: RaceFlight, rivals: Array[Rival]) -> void:
	_distance_m = flight.distance_m
	_total = rivals.size() + 1
	place = 1
	tied = false
	dropped = 0
	_waiting = 0
	nearest = null
	_pilots.clear()
	var leader := _distance_m
	for rival in rivals:
		if rival.dnf:
			dropped += 1
			continue
		if rival.freshness <= 0.0:
			_waiting += 1
			continue
		_pilots.append(rival)
		leader = maxf(leader, rival.distance_m)
		var delta := rival.gap_mm
		if not rival.ranked:
			_waiting += 1
		if delta > 0:
			place += 1
		elif delta == 0:
			tied = true
		if not nearest and rival.ranked:
			nearest = rival
	horizon_m = leader * duration_ms / ms if ms > 0.0 and leader > 0.0 else 0.0
	show()
	queue_redraw()


func _draw() -> void:
	var rank := "TIED %d" % place if tied else str(place)
	if _waiting > 0:
		rank = "-"
	_text(Vector2(1004, 46), "PLACE", 19, MUTED)
	_text(Vector2(1060, 47), "%s / %d" % [rank, _total], 30, ICE, 180, HORIZONTAL_ALIGNMENT_RIGHT)
	if dropped:
		_text(Vector2(1060, 46), "%d DNF" % dropped, 16, ALERT)
	_track()


func _track() -> void:
	var end := START + Vector2.RIGHT * SPAN
	draw_line(START, end, Color(INK, 0.75), 5, true)
	draw_line(START, end, Color(MUTED, 0.75), 1.5, true)
	if horizon_m <= 0.0:
		return
	var me := START.lerp(end, _distance_m / horizon_m)
	draw_line(START, me, mine, 2, true)
	var marks := PackedVector2Array([me])
	for rival in _pilots:
		var point := _stack_mark(START.lerp(end, rival.distance_m / horizon_m), marks)
		marks.append(point)
		draw_circle(point, 4, Color(INK, 0.85), true, -1, true)
		draw_circle(point, 3, rival.tint, true, -1, true)
	draw_circle(me, 5.5, INK, true, -1, true)
	draw_circle(me, 4.5, ICE, false, 1.5, true)
	draw_circle(me, 3.2, mine, true, -1, true)


func _stack_mark(point: Vector2, marks: PackedVector2Array) -> Vector2:
	for dx: int in [0, 7, -7, 14, -14, 21, -21]:
		for dy: int in [0, -9, 9, -16, 16]:
			var spot := point + Vector2(dx, dy)
			if not _occupied(spot, marks):
				return spot
	return point


func _occupied(point: Vector2, marks: PackedVector2Array) -> bool:
	if point.distance_squared_to(marks[0]) < 81.0:
		return true
	for mark in marks:
		if point.distance_squared_to(mark) < 49.0:
			return true
	return false
