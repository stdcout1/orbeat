class_name RaceRoomMenu
extends FlightConsole

signal download
signal approve(id: int)
signal launch
signal back

var _roster := RoomRoster.new()
var _heading: Label
var _value: Label
var _copy: Button
var _on_copied: JavaScriptObject
var _on_denied: JavaScriptObject
var _song: Label
var _detail: Label
var _status: Label
var _hint: Label
var _download: Button
var _approve: Button
var _launch: Button
var _leave: Button
var _return: Button
var _asking := -1
var _pending := -1


func _ready() -> void:
	super()
	add_child(_roster)
	_heading = caption(self, "", Rect2(81, 178, 510, 40), 24, SIGNAL)
	_value = caption(self, "", Rect2(77, 207, 390, 90), 76, ICE, true)
	_copy = action(self, "Copy", Rect2(415, 235, 108, 42), 20)
	_copy.pressed.connect(_copy_code)
	_song = caption(self, "", Rect2(80, 300, 510, 84), 26)
	_song.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_song.max_lines_visible = 2
	_song.mouse_filter = MOUSE_FILTER_PASS
	_detail = caption(self, "", Rect2(81, 381, 510, 38), 18, MUTED)
	_status = caption(self, "", Rect2(81, 423, 510, 62), 20, SIGNAL)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint = caption(self, "", Rect2(81, 487, 510, 62), 17, MUTED)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_download = action(self, "Download and save", Rect2(80, 556, 285, 54), 20, true)
	_download.pressed.connect(_request)
	_approve = action(self, "", Rect2(80, 556, 510, 54), 18, true)
	_approve.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_approve.pressed.connect(_allow)
	_launch = action(self, "Launch", Rect2(80, 625, 212, 55), 22, true)
	_launch.pressed.connect(launch.emit)
	_leave = action(self, "Leave", Rect2(318, 625, 110, 55), 19)
	_leave.pressed.connect(back.emit)
	_return = action(self, "Back to menu", Rect2(80, 556, 260, 56), 21, true)
	_return.pressed.connect(back.emit)
	visibility_changed.connect(_reset)


func _reset() -> void:
	_pending = -1
	_copy.text = "Copy"


func _copy_code() -> void:
	if OS.has_feature("web"):
		var clipboard: JavaScriptObject = JavaScriptBridge.get_interface("navigator").clipboard
		if not clipboard or not clipboard.writeText:
			_copy_failed([])
			return
		_on_copied = JavaScriptBridge.create_callback(_copied)
		_on_denied = JavaScriptBridge.create_callback(_copy_failed)
		clipboard.writeText(_value.text).then(_on_copied, _on_denied)
	else:
		DisplayServer.clipboard_set(_value.text)
		_copy.text = "Copied" if DisplayServer.clipboard_get() == _value.text else "Try again"


func _copied(_args: Array) -> void:
	_copy.text = "Copied"


func _copy_failed(_args: Array) -> void:
	_copy.text = "Try again"


func _request() -> void:
	_download.disabled = true
	_copy.grab_focus()
	download.emit()


func _allow() -> void:
	_pending = _asking
	_approve.disabled = true
	_copy.grab_focus()
	approve.emit(_asking)


func show_room(data: Dictionary, status: String, allow_download: bool) -> void:
	var seats: Array = data.seats.duplicate()
	seats.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	_roster.show_seats(seats, data.id, data.host)
	var host: bool = data.id == data.host
	var offer: Dictionary = data.offer
	_heading.text = "Invite code"
	_value.text = data.code
	_copy.show()
	_song.show()
	_song.text = offer.title
	_song.tooltip_text = offer.title
	var tier := str(offer.map_id).trim_prefix("full.").capitalize()
	var size_text := String.humanize_size(offer.size) if offer.size > 0 else "No download"
	_detail.text = "%s    /    %s    /    %s" % [tier, clock_text(offer.duration_ms), size_text]
	_status.text = status
	_status.position.y = 423
	_status.size.y = 62
	_hint.show()
	_download.visible = not host and allow_download and offer.size > 0
	_download.disabled = not _download.visible
	_launch.visible = host
	_launch.disabled = (
		seats.size() < 2 or not seats.all(func(seat: Dictionary) -> bool: return seat.loaded)
	)
	_leave.show()
	_return.hide()
	_update_consent(host, seats)
	if not get_viewport().gui_get_focus_owner():
		_copy.grab_focus()


func _update_consent(host: bool, seats: Array) -> void:
	_asking = -1
	if host:
		for seat: Dictionary in seats:
			if seat.asking:
				_asking = seat.id
				_approve.text = "Approve #%d   %s" % [seat.id, seat.name]
				break
	if not seats.any(func(seat: Dictionary) -> bool: return seat.id == _pending and seat.asking):
		_pending = -1
	_approve.visible = _asking >= 0
	_approve.disabled = _pending >= 0
	if _approve.visible:
		_hint.text = "This pilot can keep a copy of the map and audio.\nOnly approve people you know."
	elif host:
		_hint.text = "Launch with 2-16 pilots once everyone is ready."
	elif _download.visible:
		_hint.text = ("Ask to save the map and audio on this device, or\nleave and import your own copy.")
	else:
		_hint.text = "The host launches when everyone is ready."


func show_places(
	heading: String, rank: int, my_id: int, seats: Array, rows: Array, stats: String
) -> void:
	_roster.show_places(seats, rows, my_id)
	_heading.text = heading
	_value.text = "#%d / %d" % [rank, rows.size()]
	_copy.hide()
	_song.hide()
	_detail.text = ""
	_status.text = stats
	_status.position.y = 320
	_status.size.y = 190
	_hint.hide()
	_download.hide()
	_approve.hide()
	_launch.hide()
	_leave.hide()
	_return.show()
	_return.grab_focus()
