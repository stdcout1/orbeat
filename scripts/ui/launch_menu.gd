class_name LaunchMenu
extends FlightConsole

signal import_requested
signal select_song(index: int)
signal select_map(tier: String)
signal enter(mode: String, username: String, code: String)
signal pilot_changed(username: String)
signal download
signal approve(id: int)
signal launch
signal back

const TIERS := ["easy", "normal", "hard", "expert"]

var _art := LaunchArt.new()
var _form := Control.new()
var _library := LaunchLibrary.new()
var _timeline := LaunchTimeline.new()
var _friends := Control.new()
var _room := RaceRoomMenu.new()
var _status := Control.new()
var _name: LineEdit
var _code: LineEdit
var _host: Button
var _share := CheckBox.new()
var _permission: Label
var _on_paste: JavaScriptObject
var _on_denied: JavaScriptObject
var _title: Label
var _notice: Label
var _play: Button
var _online: Button
var _invite: Button
var _tiers: Array[Button] = []
var _maps: Button
var _import_zip: Button
var _status_title: Label
var _status_value: Label
var _status_details: Label
var _return: Button


func _ready() -> void:
	super()
	add_child(_art)
	add_child(_form)
	add_child(_status)
	add_child(_room)
	_room.download.connect(download.emit)
	_room.approve.connect(approve.emit)
	_room.launch.connect(launch.emit)
	_room.back.connect(back.emit)
	_room.hide()
	add_child(_library)
	_library.selected.connect(_choose_track)
	_library.canceled.connect(_close_library)
	_library.hide()
	for container in [_form, _status, _friends]:
		container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_form()
	_form.add_child(_friends)
	_build_friends()
	_build_status()
	_friends.hide()


func pilot_name() -> String:
	return _name.text.strip_edges()


func configure_pilot(username: String) -> void:
	_name.text = username
	_pilot(username)


func _pilot(username: String) -> void:
	_art.paint(pilot_hue(username.strip_edges()))
	pilot_changed.emit(username.strip_edges())


func set_tracks(entries: Array[SongLibrary.Entry], index: int) -> void:
	_library.set_tracks(entries, index)
	_maps.disabled = entries.is_empty()
	_maps.focus_mode = FOCUS_NONE if _maps.disabled else FOCUS_ALL
	var entry := entries[index] if not entries.is_empty() else null
	_title.text = entry.title if entry else "Import a map"
	_title.tooltip_text = _title.text
	var font := _title.get_theme_font("font")
	for pixels in range(32, 21, -1):
		var width := font.get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
		if width <= _title.size.x or pixels == 22:
			_title.add_theme_font_size_override("font_size", pixels)
			break
	for i in TIERS.size():
		_tiers[i].disabled = not entry or "full." + TIERS[i] not in entry.map_ids
		_tiers[i].focus_mode = FOCUS_NONE if _tiers[i].disabled else FOCUS_ALL


func set_chart(chart: ChartMap, length_ms: int) -> void:
	_timeline.set_chart(chart, length_ms)
	for i in TIERS.size():
		_tiers[i].button_pressed = chart != null and chart.tier == TIERS[i]
	for button in [_play, _online, _host]:
		button.disabled = not chart
		button.focus_mode = FOCUS_ALL if chart else FOCUS_NONE
	_timeline.visible = chart != null and not _friends.visible
	set_shareable(false)
	_notice.text = ""


func set_shareable(can_share: bool) -> void:
	_share.button_pressed = false
	_share.visible = can_share and not _host.disabled
	if _host.disabled:
		_permission.text = "Join with just a code. To host, select a map first."
	elif _share.visible:
		_permission.text = (
			"For this room only. You approve who can keep a copy.\n"
			+ "Leave unchecked to host without sharing."
		)
	else:
		_permission.text = "If you host, everyone needs their own copy."


func show_menu(message := "") -> void:
	show()
	_status.hide()
	_room.hide()
	_library.hide()
	_form.show()
	_art.in_menu = true
	_friends.hide()
	_share.button_pressed = false
	_timeline.visible = not _play.disabled
	for button in [_play, _online, _invite]:
		button.show()
	_notice.text = message
	_focus_action()


func _focus_action() -> void:
	if _friends.visible:
		_code.grab_focus()
	elif _play.disabled:
		_import_zip.grab_focus()
	else:
		_play.grab_focus()


func _open_library() -> void:
	_share.button_pressed = false
	_form.hide()
	_art.in_menu = false
	_library.open()


func _close_library() -> void:
	_library.hide()
	_form.show()
	_art.in_menu = true
	_maps.grab_focus()


func _choose_track(index: int) -> void:
	select_song.emit(index)
	if _library.visible:
		_close_library()
		_focus_action()


func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _library.is_visible_in_tree():
		_close_library()
	elif _friends.is_visible_in_tree():
		show_menu()
	elif _room.is_visible_in_tree():
		back.emit()
	else:
		return
	get_viewport().set_input_as_handled()


func _show_panel(panel: Control) -> void:
	show()
	_form.hide()
	_library.hide()
	_share.button_pressed = false
	_art.in_menu = false
	_status.visible = panel == _status
	_room.visible = panel == _room


func show_room(data: Dictionary, status: String, allow_download: bool) -> void:
	_show_panel(_room)
	_room.show_room(data, status, allow_download)


func show_places(
	heading: String, rank: int, my_id: int, seats: Array, rows: Array, stats: String
) -> void:
	_show_panel(_room)
	_room.show_places(heading, rank, my_id, seats, rows, stats)


func show_status(title: String, value: String, summary: String, button := "Cancel") -> void:
	_show_panel(_status)
	_status_title.text = title
	_status_value.text = value
	_status_details.text = summary
	_return.visible = not button.is_empty()
	if _return.visible:
		_return.text = button
		_return.grab_focus()


func _build_form() -> void:
	_play = action(_form, "PLAY", Rect2(80, 192, 300, 96), 68, true)
	_play.add_theme_font_override("font", HEAD)
	_play.icon = preload("res://scripts/ui/library/play.svg")
	_play.add_theme_constant_override("h_separation", 20)
	for state in ["normal", "pressed", "hover", "disabled"]:
		var style := _play.get_theme_stylebox(state)
		style.content_margin_left = 56
		style.content_margin_right = 56
	_play.tooltip_text = "Play solo"
	_play.pressed.connect(_submit.bind("solo"))

	_title = caption(_form, "", Rect2(80, 306, 290, 60), 32)
	_title.mouse_filter = MOUSE_FILTER_PASS
	_maps = action(_form, "Maps", Rect2(373, 314, 96, 44), 18)
	_maps.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_maps.tooltip_text = "Browse built-in and imported maps"
	_maps.pressed.connect(_open_library)
	_maps.draw.connect(_draw_list_icon)
	_import_zip = action(_form, "+ Import", Rect2(484, 314, 100, 44), 18)
	_import_zip.tooltip_text = "Choose an m2m ZIP with a map and audio"
	_import_zip.pressed.connect(import_requested.emit)

	var group := ButtonGroup.new()
	for i in TIERS.size():
		var b := action(_form, TIERS[i].capitalize(), Rect2(80 + 135 * i, 371, 100, 44), 19)
		b.toggle_mode = true
		b.button_group = group
		b.pressed.connect(select_map.emit.bind(TIERS[i]))
		_tiers.append(b)
	_place(_form, _timeline, Rect2(80, 432, 504, 140))

	_online = action(_form, "Find a rival", Rect2(421, 196, 168, 40), 19)
	_online.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_online.tooltip_text = "Public queue for this song and difficulty"
	_online.pressed.connect(_submit.bind("queue"))
	_invite = action(_form, "Race a friend", Rect2(421, 243, 168, 40), 19)
	_invite.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_invite.tooltip_text = "Race friends by invite code (2-16 pilots)"
	_invite.pressed.connect(_open_friends)

	_notice = caption(_form, "", Rect2(81, 572, 566, 70), 16, ALERT)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caption(_form, "Steer", Rect2(81, 643, 55, 36), 18, ICE)
	caption(_form, "WASD or arrows", Rect2(144, 643, 165, 36), 16, MUTED)
	caption(_form, "Boost", Rect2(312, 643, 64, 36), 18, ICE)
	caption(_form, "Space on the beat", Rect2(381, 643, 235, 36), 16, MUTED)
	caption(_form, "Flashing lights and fast motion", Rect2(946, 644, 293, 35), 15, MUTED)
	_name = field(_form, "Your name", Rect2(944, 562, 202, 42), 16)
	_name.tooltip_text = "Your name sets your orb colour"
	_name.text_changed.connect(_pilot)
	_name.text_submitted.connect(_focus_action.unbind(1))


func _draw_list_icon() -> void:
	var ink := SIGNAL if _maps.is_hovered() or _maps.has_focus() else ICE
	for i in 3:
		var y := 16 + i * 6
		_maps.draw_line(Vector2(20, y), Vector2(37, y), ink, 2, true)


func _open_friends() -> void:
	for button in [_play, _online, _invite]:
		button.hide()
	_friends.show()
	_timeline.hide()
	_share.button_pressed = false
	_code.clear()
	_notice.text = ""
	_code.grab_focus()


func _build_friends() -> void:
	_code = field(_friends, "Room code", Rect2(80, 184, 163, 44), 6)
	_code.text_submitted.connect(_submit.bind("join").unbind(1))
	action(_friends, "Paste", Rect2(252, 184, 80, 44), 18).pressed.connect(_paste_code)
	action(_friends, "Join", Rect2(345, 181, 130, 50), 21, true).pressed.connect(
		_submit.bind("join")
	)
	action(_friends, "Back", Rect2(497, 184, 85, 44), 19).pressed.connect(show_menu)
	_host = action(_friends, "Host", Rect2(80, 249, 110, 44), 21)
	_host.disabled = true
	_host.pressed.connect(_submit.bind("create"))
	caption(_friends, "Lock in the map and difficulty below.", Rect2(205, 249, 390, 44), 17, MUTED)
	_share.text = "Share this map and audio. I have permission."
	_share.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_share.add_theme_color_override("font_pressed_color", SIGNAL)
	_share.add_theme_constant_override("h_separation", 10)
	_share.draw.connect(_draw_share_box)
	_place(_friends, _share, Rect2(77, 443, 510, 44))
	_permission = caption(_friends, "", Rect2(81, 488, 510, 72), 16, MUTED)
	set_shareable(false)


func _draw_share_box() -> void:
	if not _share.button_pressed:
		_share.draw_rect(Rect2(4, 14, 16, 16), MUTED, false, 2)


func _paste_code() -> void:
	_code.grab_focus()
	if OS.has_feature("web"):
		var clipboard: JavaScriptObject = JavaScriptBridge.get_interface("navigator").clipboard
		if not clipboard or not clipboard.readText:
			_paste_denied([])
			return
		_on_paste = JavaScriptBridge.create_callback(_fill_code)
		_on_denied = JavaScriptBridge.create_callback(_paste_denied)
		clipboard.readText().then(_on_paste, _on_denied)
	else:
		_fill_code([DisplayServer.clipboard_get()])


func _paste_denied(_args: Array) -> void:
	if _code.is_visible_in_tree():
		_notice.text = "Paste unavailable. Type the six-character invite code."


func _fill_code(args: Array) -> void:
	if not _code.is_visible_in_tree():
		return
	var code := str(args[0]).strip_edges().to_upper()
	if code.length() != 6:
		_notice.text = "Copy the six-character code from your friend."
		return
	_notice.text = ""
	_code.text = code
	_code.caret_column = code.length()


func _build_status() -> void:
	_status_title = caption(_status, "", Rect2(82, 235, 550, 42), 29, SIGNAL)
	_status_value = caption(_status, "", Rect2(78, 274, 585, 102), 65, ICE)
	_status_details = caption(_status, "", Rect2(82, 389, 567, 112), 20, ICE)
	_status_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_return = action(_status, "", Rect2(87, 532, 234, 58), 22, true)
	_return.pressed.connect(back.emit)
	_status.hide()


func _submit(mode: String) -> void:
	var username := _name.text.strip_edges()
	if not valid_name(username):
		_notice.text = "Use 1–16 letters (A–Z), digits, _ or - for your name."
		_name.grab_focus()
		return
	if mode == "join" and _code.text.strip_edges().length() != 6:
		_notice.text = "Enter the six-character code from your friend."
		_code.grab_focus()
		return
	_notice.text = ""
	if mode == "create" and _share.is_visible_in_tree() and _share.button_pressed:
		mode = "share"
	_share.button_pressed = false
	enter.emit(mode, username, _code.text.strip_edges().to_upper() if mode == "join" else "")


static func valid_name(value: String) -> bool:
	return RaceLink.valid_name(value)
