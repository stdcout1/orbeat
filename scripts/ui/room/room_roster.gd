class_name RoomRoster
extends FlightConsole

const STRIDE := 34
const ASKING := Color("ffdc9d")


class PilotRow:
	extends FlightConsole

	var number: Label
	var pilot: Label
	var role: Label
	var badge: Label
	var tint: Color

	func _ready() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE
		number = caption(self, "", Rect2(0, 0, 37, STRIDE), 16, MUTED)
		pilot = caption(self, "", Rect2(64, 0, 253, STRIDE), 16)
		role = caption(self, "", Rect2(317, 0, 90, STRIDE), 16, SIGNAL, true)
		badge = caption(self, "", Rect2(400, 0, 115, STRIDE), 15)
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	func set_pilot(seat: Dictionary, mine: bool) -> void:
		pilot.text = seat.name
		role.text = "YOU" if mine else ""
		tint = Color.from_hsv(seat.hue / 360.0, 0.62, 1.0)
		queue_redraw()

	func _draw() -> void:
		var center := Vector2(44, STRIDE / 2)
		draw_circle(center, 10, Color(tint, 0.16), true, -1, true)
		draw_circle(center, 6, tint, true, -1, true)
		draw_circle(center + Vector2(-2, -2), 2, Color(ICE, 0.74), true, -1, true)


var _heading: Label
var _count: Label
var _pilots: Array[PilotRow] = []
var _glass := StyleBoxFlat.new()
var _height := 0


func _ready() -> void:
	super()
	_glass.bg_color = Color(INK, 0.86)
	_glass.corner_radius_top_left = 52
	_glass.corner_radius_bottom_right = 52
	_glass.corner_detail = 16
	_glass.border_color = Color(SIGNAL, 0.32)
	_glass.border_width_top = 1
	_heading = caption(self, "", Rect2(700, 51, 305, 46), 31, ICE, true)
	_count = caption(self, "", Rect2(1005, 51, 210, 46), 17, SIGNAL)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for i in 16:
		var row := PilotRow.new()
		_place(self, row, Rect2(700, 111 + i * STRIDE, 515, STRIDE))
		_pilots.append(row)


func _draw() -> void:
	draw_style_box(_glass, Rect2(671, 35, 574, _height))
	draw_line(Vector2(700, 102), Vector2(1215, 102), Color(MUTED, 0.32), 1)


func _header(title: String, detail: String, count: int) -> void:
	_heading.text = title
	_count.text = detail
	_height = 96 + count * STRIDE
	for i in _pilots.size():
		_pilots[i].visible = i < count
	queue_redraw()


func show_seats(seats: Array, my_id: int, host: int) -> void:
	_header("Pilots", "%d / 16" % seats.size(), seats.size())
	for i in seats.size():
		var seat: Dictionary = seats[i]
		var row := _pilots[i]
		row.set_pilot(seat, seat.id == my_id)
		row.number.text = "#%d" % seat.id
		if seat.id == host:
			row.role.text = "HOST   YOU" if my_id == host else "HOST"
		row.badge.text = "Ready" if seat.loaded else ("Asking" if seat.asking else "Waiting")
		row.badge.modulate = SIGNAL if seat.loaded else (ASKING if seat.asking else MUTED)


func show_places(seats: Array, rows: Array, my_id: int) -> void:
	_header("Standings", "Distance", rows.size())
	var by_id := {}
	for seat: Dictionary in seats:
		by_id[seat.id] = seat
	var order := rows.duplicate()
	order.sort_custom(_ahead)
	var place := 0
	for i in order.size():
		var result: Dictionary = order[i]
		if i == 0 or result.mm != order[i - 1].mm:
			place = i + 1
		var row := _pilots[i]
		row.set_pilot(by_id[result.id], result.id == my_id)
		row.number.text = "" if result.dnf else str(place)
		row.badge.text = "DNF" if result.dnf else "%.3f m" % (result.mm / 1000.0)
		row.badge.modulate = ALERT if result.dnf else ICE


func _ahead(a: Dictionary, b: Dictionary) -> bool:
	if a.dnf != b.dnf:
		return not a.dnf
	return a.id < b.id if a.mm == b.mm else a.mm > b.mm
