class_name LaunchMenu
extends FlightConsole

signal import_requested
signal community_requested
signal preview_requested
signal preview_stopped
signal select_song(index: int)
signal select_map(tier: String)
signal enter(mode: String, username: String, code: String)
signal pilot_changed(username: String)
signal download
signal approve(id: int)
signal launch
signal back

enum Page { HOME, SOLO, MULTIPLAYER, FRIENDS }

const TIERS := ["easy", "normal", "hard", "expert"]

var _page := Page.HOME
var _art := LaunchArt.new()
var _form := Control.new()
var _home := Control.new()
var _setup := Control.new()
var _join := Control.new()
var _friends := Control.new()
var _library := LaunchLibrary.new()
var _timeline := LaunchTimeline.new()
var _empty: Label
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
var _difficulty: Label
var _notice: Label
var _play: Button
var _multiplayer: Button
var _community: Button
var _start: Button
var _practice: Button
var _left_hint: Label
var _right_hint: Label
var _online: Button
var _invite: Button
var _tiers: Array[Button] = []
var _maps: Button
var _import_zip: Button
var _preview: Button
var _previewing := false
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
	_form.add_child(_home)
	_form.add_child(_setup)
	_build_home()
	_build_setup()
	_build_status()
	for container in [_form, _status, _home, _setup, _join, _friends]:
		container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_setup.hide()
	visibility_changed.connect(_leave_selection)


func pilot_name() -> String:
	return _name.text.strip_edges()


func configure_pilot(username: String) -> void:
	_name.text = username
	_pilot(username)


func _pilot(username: String) -> void:
	_art.paint(pilot_hue(username.strip_edges()))
	pilot_changed.emit(username.strip_edges())


func _available(button: Button, enabled: bool) -> void:
	button.disabled = not enabled
	button.focus_mode = FOCUS_ALL if enabled else FOCUS_NONE
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND if enabled else CURSOR_ARROW


func set_tracks(entries: Array[SongLibrary.Entry], index: int) -> void:
	_leave_selection()
	_library.set_tracks(entries, index)
	_available(_maps, not entries.is_empty())
	var entry := entries[index] if not entries.is_empty() else null
	_title.text = entry.title if entry else "No local maps"
	_maps.tooltip_text = _title.text + "\nBrowse maps on this device"
	var font := _title.get_theme_font("font")
	for pixels in range(42, 21, -2):
		var width := font.get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
		if width <= _title.size.x or pixels == 22:
			_title.add_theme_font_size_override("font_size", pixels)
			break
	for i in TIERS.size():
		_available(_tiers[i], entry and "full." + TIERS[i] in entry.map_ids)


func set_chart(chart: ChartMap, length_ms: int) -> void:
	_stop_preview()
	_timeline.set_chart(chart, length_ms)
	for i in TIERS.size():
		_tiers[i].button_pressed = chart != null and chart.tier == TIERS[i]
	for button in [_start, _practice, _online, _host, _preview]:
		_available(button, chart != null)
	_update_timeline()
	set_shareable(false)
	_notice.text = ""


func _update_timeline() -> void:
	_timeline.visible = _page != Page.FRIENDS and not _start.disabled
	_empty.visible = _page != Page.FRIENDS and _start.disabled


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


func set_previewing(active: bool) -> void:
	_previewing = active
	_preview.text = "Stop preview" if active else "Preview"
	_inset_icon(_preview, 6 if active else 25, 5)
	_preview.icon = (
		preload("res://scripts/ui/library/stop.svg")
		if active
		else preload("res://scripts/ui/library/preview.svg")
	)


func _toggle_preview() -> void:
	if _previewing:
		_stop_preview()
	else:
		preview_requested.emit()


func _stop_preview() -> void:
	if _previewing:
		set_previewing(false)
		preview_stopped.emit()


func _leave_selection() -> void:
	_stop_preview()
	_share.button_pressed = false


func show_menu(message := "") -> void:
	_show_page(Page.HOME, message)


func show_setup(message := "") -> void:
	_show_page(Page.SOLO, message)


func return_to_setup(message := "") -> void:
	_show_page(Page.SOLO if _page == Page.HOME else _page, message)


func return_from_community() -> void:
	_show_page(_page)
	if _page == Page.HOME:
		_community.grab_focus()


func _show_page(page: Page, message := "") -> void:
	_page = page
	_show_panel(_form)
	_home.visible = page == Page.HOME
	_setup.visible = not _home.visible
	var solo := page == Page.SOLO
	var friends := page == Page.FRIENDS
	_start.visible = solo
	_practice.visible = solo
	_preview.visible = solo
	_online.visible = page == Page.MULTIPLAYER
	_invite.visible = _online.visible
	_join.visible = friends
	_friends.visible = friends
	_update_timeline()
	_maps.position.y = 332 if friends else 230
	_difficulty.position.y = _maps.position.y + 72
	for button in _tiers:
		button.position.y = _difficulty.position.y
	_left_hint.visible = not friends
	_right_hint.visible = not friends
	_left_hint.text = "Steer   WASD or arrows" if solo else "Same map and difficulty"
	_right_hint.text = "Boost   K or L on the beat" if solo else "Private room, 2–16 pilots"
	_code.clear()
	_notice.text = message
	_art.reveal(_home if _home.visible else _setup, _home.visible)
	_focus_action()


func _focus_action() -> void:
	match _page:
		Page.HOME:
			_play.grab_focus()
		Page.SOLO:
			(_import_zip if _start.disabled else _start).grab_focus()
		Page.MULTIPLAYER:
			(_invite if _online.disabled else _online).grab_focus()
		Page.FRIENDS:
			_code.grab_focus()


func _go_back() -> void:
	match _page:
		Page.FRIENDS:
			_show_page(Page.MULTIPLAYER)
			_invite.grab_focus()
		Page.MULTIPLAYER:
			show_menu()
			_multiplayer.grab_focus()
		Page.SOLO:
			show_menu()
		Page.HOME:
			_play.grab_focus()


func _open_library() -> void:
	_show_panel(_library)
	_library.open()
	_art.reveal(_library, false)


func _close_library() -> void:
	_show_panel(_form)
	_art.reveal(_setup, false)
	_maps.grab_focus()


func _choose_track(index: int) -> void:
	select_song.emit(index)
	if _library.visible:
		_close_library()
		_focus_action()


func _choose_tier(tier: String) -> void:
	_leave_selection()
	select_map.emit(tier)


func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if _library.is_visible_in_tree():
		_close_library()
	elif _form.is_visible_in_tree():
		_go_back()
	elif _room.is_visible_in_tree():
		back.emit()
	else:
		return
	get_viewport().set_input_as_handled()


func _show_panel(panel: Control) -> void:
	_leave_selection()
	show()
	_form.visible = panel == _form
	_library.visible = panel == _library
	_art.in_menu = _form.visible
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


func _build_home() -> void:
	_play = action(_home, "PLAY", Rect2(86, 280, 474, 94), 60, true)
	_play.icon = preload("res://scripts/ui/library/play.svg")
	_play.pressed.connect(show_setup)
	_multiplayer = action(_home, "MULTIPLAYER", Rect2(86, 393, 474, 94), 53)
	_multiplayer.icon = preload("res://scripts/ui/library/pilots.svg")
	_multiplayer.pressed.connect(_show_page.bind(Page.MULTIPLAYER))
	_community = action(_home, "LIBRARY", Rect2(86, 506, 474, 94), 53)
	_community.icon = preload("res://scripts/ui/community/library.svg")
	_community.tooltip_text = "Browse and download community maps"
	_community.pressed.connect(community_requested.emit)
	for button: Button in [_play, _multiplayer, _community]:
		if button != _play:
			_outline(button)
		button.add_theme_font_override("font", HEAD)
		_inset_icon(button, 55, 30 if button == _play else 20)
		LaunchArt.Cue.new(button, INK if button == _play else SIGNAL)
		for state in ["normal", "pressed", "hover", "hover_pressed", "disabled", "focus"]:
			var style := button.get_theme_stylebox(state) as StyleBoxFlat
			style.skew.x = 0.15


func _inset_icon(button: Button, margin: float, gap := 10) -> void:
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_constant_override("h_separation", gap)
	for state in ["normal", "pressed", "hover", "hover_pressed", "disabled", "focus"]:
		button.get_theme_stylebox(state).content_margin_left = margin


func _outline(button: Button) -> void:
	for state in ["normal", "pressed", "hover", "hover_pressed", "focus"]:
		var style := button.get_theme_stylebox(state) as StyleBoxFlat
		style.corner_radius_top_left = 40
		style.corner_radius_bottom_right = 40
		style.corner_detail = 12
		style.set_border_width_all(2)
		style.border_color = Color(ICE, 0.46) if state == "normal" else SIGNAL
		if state == "normal":
			style.bg_color = Color(MUTED, 0.07)


func _build_setup() -> void:
	_start = action(_setup, "START", Rect2(84, 521, 169, 68), 40, true)
	_start.add_theme_font_override("font", HEAD)
	_start.pressed.connect(_submit.bind("solo"))
	_online = action(_setup, "Find a rival", Rect2(84, 521, 246, 68), 23, true)
	_online.pressed.connect(_submit.bind("queue"))
	_invite = action(_setup, "Race a friend", Rect2(345, 521, 245, 68), 23)
	_invite.pressed.connect(_show_page.bind(Page.FRIENDS))
	_outline(_invite)
	_setup.add_child(_join)
	_build_join()
	_build_maps()
	_practice = action(_setup, "Practice", Rect2(267, 521, 142, 68), 21)
	_practice.tooltip_text = "Fly this course with just the main beats"
	_practice.pressed.connect(_submit.bind("practice"))
	_outline(_practice)
	_preview = action(_setup, "", Rect2(423, 521, 167, 68), 18)
	_outline(_preview)
	_preview.pressed.connect(_toggle_preview)
	_preview.tooltip_text = "Listen to a short clip of this song"
	set_previewing(false)
	_setup.add_child(_friends)
	_build_friends()
	var previous := action(_setup, "Back", Rect2(78, 181, 100, 44), 18)
	previous.icon = preload("res://scripts/ui/library/back.svg")
	_inset_icon(previous, 6)
	previous.pressed.connect(_go_back)
	_left_hint = caption(_setup, "", Rect2(81, 600, 250, 44), 17, MUTED)
	_right_hint = caption(_setup, "", Rect2(340, 600, 255, 44), 17, MUTED)
	for hint in [_left_hint, _right_hint]:
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice = caption(_form, "", Rect2(81, 642, 535, 68), 16, ALERT)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_name = field(_form, "Your name", Rect2(944, 562, 202, 42), 16)
	_name.tooltip_text = "Your name sets your orb colour"
	_name.text_changed.connect(_pilot)
	_name.text_submitted.connect(_focus_action.unbind(1))
	set_tracks([], 0)
	set_chart(null, 0)


func _build_maps() -> void:
	_maps = action(_setup, "Maps", Rect2(80, 230, 512, 68), 19)
	_maps.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_maps.pressed.connect(_open_library)
	_maps.draw.connect(_draw_list_icon)
	for state in ["normal", "pressed", "hover", "hover_pressed", "disabled", "focus"]:
		_maps.get_theme_stylebox(state).content_margin_right = 16
	var surface := _maps.get_theme_stylebox("normal") as StyleBoxFlat
	surface.bg_color = Color(ICE, 0.055)
	_title = caption(_maps, "", Rect2(16, 0, 380, 68), 42, ICE, true)
	_import_zip = action(_setup, "+ Import", Rect2(476, 181, 116, 44), 18)
	_import_zip.tooltip_text = "Choose an m2m ZIP with a map and audio"
	_import_zip.pressed.connect(_leave_selection)
	_import_zip.pressed.connect(import_requested.emit)
	_difficulty = caption(_setup, "Difficulty", Rect2(83, 302, 105, 46), 18, MUTED)
	var group := ButtonGroup.new()
	for i in TIERS.size():
		var b := action(_setup, TIERS[i].capitalize(), Rect2(192 + 101 * i, 302, 94, 46), 19)
		b.toggle_mode = true
		b.button_group = group
		b.pressed.connect(_choose_tier.bind(TIERS[i]))
		_tiers.append(b)
	_place(_setup, _timeline, Rect2(84, 358, 504, 140))
	_empty = caption(
		_setup, "Import a map ZIP or open Library from Home.", Rect2(84, 358, 504, 140), 20, ICE
	)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _draw_list_icon() -> void:
	var ink := SIGNAL if _maps.is_hovered() or _maps.has_focus() else ICE
	for i in 3:
		var y := 28 + i * 6
		_maps.draw_line(Vector2(414, y), Vector2(431, y), ink, 2, true)


func _build_join() -> void:
	_code = field(_join, "Room code", Rect2(80, 236, 220, 48), 6)
	_code.text_submitted.connect(_submit.bind("join").unbind(1))
	action(_join, "Paste", Rect2(308, 236, 100, 48), 19).pressed.connect(_paste_code)
	action(_join, "Join", Rect2(420, 234, 170, 52), 22, true).pressed.connect(_submit.bind("join"))


func _build_friends() -> void:
	caption(_friends, "Host a room   /   2–16 pilots", Rect2(83, 297, 475, 38), 18, SIGNAL)
	_share.text = "Share this map and audio. I have permission."
	_share.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_share.add_theme_color_override("font_pressed_color", SIGNAL)
	_share.add_theme_color_override("font_hover_pressed_color", SIGNAL)
	_share.add_theme_constant_override("h_separation", 10)
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.set_corner_radius_all(6)
	ring.set_border_width_all(2)
	ring.border_color = SIGNAL
	_share.add_theme_stylebox_override("focus", ring)
	_share.draw.connect(_draw_share_box)
	_place(_friends, _share, Rect2(77, 458, 510, 44))
	_permission = caption(_friends, "", Rect2(81, 500, 510, 56), 16, MUTED)
	_host = action(_friends, "Host", Rect2(80, 566, 220, 58), 23, true)
	_host.pressed.connect(_submit.bind("create"))


func _draw_share_box() -> void:
	var box := Rect2(4, 14, 16, 16)
	if _share.button_pressed:
		_share.draw_rect(box, SIGNAL)
		_share.draw_polyline([Vector2(7, 22), Vector2(11, 26), Vector2(17, 18)], INK, 2.5, true)
	else:
		_share.draw_rect(box, MUTED, false, 2)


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
	_leave_selection()
	enter.emit(mode, username, _code.text.strip_edges().to_upper() if mode == "join" else "")


static func valid_name(value: String) -> bool:
	return RaceLink.valid_name(value)
