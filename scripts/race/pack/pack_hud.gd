extends FlightConsole

const Rival := preload("res://scripts/race/pack/pack_rival.gd")
const START := Vector2(950, 92)
const SPAN := 292.0

var mine: Color
var place := 1
var tied := false
var dropped := 0
var nearest: Rival
var horizon_m := 0.0
var _total := 0
var _waiting := 0
var _distance_m := 0.0
var _side := ""
var _gap_mm := 0
var _pilots: Array[Rival] = []
var _nameplate: Label


func _ready() -> void:
	super()
	_nameplate = caption(self, "", Rect2(960, 142, 151, 28), 17)
	_nameplate.add_theme_constant_override("outline_size", 4)
	_nameplate.add_theme_color_override("font_outline_color", Color(INK, 0.84))
	hide()


func present(ms: float, duration_ms: int, flight: RaceFlight, rivals: Array[Rival]) -> void:
	_distance_m = flight.distance_m
	_total = rivals.size() + 1
	place = 1
	tied = false
	dropped = 0
	_waiting = 0
	var previous := nearest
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
			_gap_mm = delta
			var dx := rival.xy.x - flight.xy.x
			_side = "CENTER" if absf(dx) < 0.3 else ("LEFT" if dx < 0.0 else "RIGHT")
	horizon_m = leader * duration_ms / ms if ms > 0.0 and leader > 0.0 else 0.0
	if nearest != previous:
		_nameplate.text = nearest.pilot if nearest else ""
		if nearest:
			_nameplate.add_theme_color_override("font_color", nearest.tint.lerp(ICE, 0.44))
	show()
	queue_redraw()


func _draw() -> void:
	var rank := "TIED %d" % place if tied else str(place)
	if _waiting > 0:
		rank = "-"
	_text(Vector2(945, 48), "PLACE", 19, MUTED)
	_text(Vector2(1002, 49), "%s / %d" % [rank, _total], 32)
	if dropped:
		_text(Vector2(1160, 48), "%d DNF" % dropped, 18, ALERT, 84, HORIZONTAL_ALIGNMENT_RIGHT)
	_track()
	if nearest:
		draw_circle(Vector2(949, 156), 5, nearest.tint, true, -1, true)
		var label := "Level"
		if _gap_mm:
			var gap := absi(_gap_mm) * 0.001
			var meters := "%.1f" % gap if gap < 100.0 else str(roundi(gap))
			if gap < 0.1:
				meters = "<0.1"
			label = meters + (" m ahead" if _gap_mm > 0 else " m behind")
		_text(Vector2(1113, 155), _side, 16, MUTED, 131, HORIZONTAL_ALIGNMENT_RIGHT)
		_text(Vector2(1113, 176), label, 21, ICE, 131, HORIZONTAL_ALIGNMENT_RIGHT)
	elif _waiting:
		var hint := (
			"Farthest wins. Equal distances tie." if _distance_m == 0.0 else "Waiting for pack"
		)
		_text(Vector2(946, 163), hint, 19, MUTED)


func _track() -> void:
	var end := START + Vector2.RIGHT * SPAN
	draw_line(START, end, Color(INK, 0.75), 5, true)
	draw_line(START, end, Color(MUTED, 0.75), 1.5, true)
	for i in 5:
		var point := START.lerp(end, i / 4.0)
		draw_line(point - Vector2(0, 3), point + Vector2(0, 3), MUTED, 1, true)
	if horizon_m <= 0.0:
		return
	var me := START.lerp(end, _distance_m / horizon_m)
	draw_line(START, me, mine, 2, true)
	var marks := PackedVector2Array([me])
	for rival in _pilots:
		var point := _stack_mark(START.lerp(end, rival.distance_m / horizon_m), marks)
		marks.append(point)
		draw_circle(point, 3, Color(INK, 0.85), true, -1, true)
		draw_circle(point, 2.2, rival.tint, true, -1, true)
	draw_circle(me, 5.5, INK, true, -1, true)
	draw_circle(me, 4.5, ICE, false, 1.5, true)
	draw_circle(me, 3.2, mine, true, -1, true)
	_text(Vector2(945, 134), "0 m", 15, MUTED)
	_text(
		Vector2(1108, 134),
		"Est. %d m" % roundi(horizon_m),
		15,
		MUTED,
		136,
		HORIZONTAL_ALIGNMENT_RIGHT
	)


func _stack_mark(point: Vector2, marks: PackedVector2Array) -> Vector2:
	var lane := 0
	while _occupied(point, marks):
		lane = -lane if lane > 0 else 1 - lane
		point.y = START.y - lane * 4.0 - signi(lane) * 3.5
	return point


func _occupied(point: Vector2, marks: PackedVector2Array) -> bool:
	if point.distance_squared_to(marks[0]) < 54.0:
		return true
	for mark in marks:
		if point.distance_squared_to(mark) < 16.0:
			return true
	return false
