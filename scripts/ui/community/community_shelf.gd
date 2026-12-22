class_name CommunityShelf
extends FlightConsole

signal page_requested(offset: int)
signal download_requested(offer: Dictionary)
signal publish_requested
signal back

const PAGE_SIZE := LibraryRequest.PAGE_SIZE

var _page := Control.new()
var _permission := Control.new()
var _status := Control.new()
var _back: Button
var _filter: LineEdit
var _scroll := ScrollContainer.new()
var _rows := VBoxContainer.new()
var _empty: Label
var _range: Label
var _previous: Button
var _next: Button
var _offset := 0
var _title: Label
var _private: Button
var _publish: Button
var _message: Label
var _return: Button


func _ready() -> void:
	super()
	mouse_filter = MOUSE_FILTER_STOP
	var art := LaunchArt.new()
	art.in_menu = false
	add_child(art)
	for panel in [_page, _permission, _status]:
		add_child(panel)
		panel.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		panel.mouse_filter = MOUSE_FILTER_IGNORE
	_build_page()
	_build_permission()
	_build_status()
	for button: Button in [_private, _publish, _return]:
		var ring := button.get_theme_stylebox("focus") as StyleBoxFlat
		ring.set_expand_margin_all(5)
		ring.border_color = SIGNAL
	hide()


func _open(panel: Control) -> void:
	_page.visible = panel == _page
	_permission.visible = panel == _permission
	_status.visible = panel == _status
	show()


func show_page(items: Array, offset: int, total: int) -> void:
	_offset = offset
	for row in _rows.get_children():
		row.free()
	var counts := {}
	for offer: Dictionary in items:
		counts[offer.title] = counts.get(offer.title, 0) + 1
	for offer: Dictionary in items:
		_add_row(offer, counts[offer.title] > 1)
	_filter.clear()
	_filter.visible = not items.is_empty()
	_range.visible = not items.is_empty()
	var pages := ceili(float(total) / PAGE_SIZE)
	var page := floori(float(offset) / PAGE_SIZE) + 1
	_range.text = (
		"Page %d of %d" % [page, pages]
		if pages > 1
		else ("1 map" if total == 1 else "%d maps" % total)
	)
	_previous.visible = offset > 0
	_next.visible = offset + PAGE_SIZE < total
	_narrow("")
	_open(_page)
	if not items.is_empty():
		_rows.get_child(0).grab_focus()
	elif _previous.visible:
		_previous.grab_focus()
	else:
		_back.grab_focus()


func show_permission(title: String) -> void:
	_title.text = title
	_title.tooltip_text = title
	_open(_permission)
	_publish.disabled = false
	_private.grab_focus()


func show_busy(message: String) -> void:
	_show_status(message, "Cancel")


func show_notice(message: String) -> void:
	_show_status(message, "Back")


func _show_status(message: String, button: String) -> void:
	_message.text = message
	_return.text = button
	_open(_status)
	_return.grab_focus()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_leave()
	elif _page.visible and event is InputEventKey and event.pressed:
		_page_input(event)


func _page_input(event: InputEventKey) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	var on_row := focus != null and focus.get_parent() == _rows
	if _filter.has_focus():
		if event.is_action_pressed("ui_down"):
			_focus_match()
		else:
			return
	elif on_row and event.is_action_pressed("ui_accept"):
		if _scroll.get_global_rect().encloses(focus.get_global_rect()):
			return
		_scroll.ensure_control_visible(focus)
	elif event.is_action_pressed("ui_page_up") or (on_row and event.is_action_pressed("ui_left")):
		_turn(_previous, -1)
	elif (
		event.is_action_pressed("ui_page_down") or (on_row and event.is_action_pressed("ui_right"))
	):
		_turn(_next, 1)
	elif (
		_filter.visible
		and event.unicode > 32
		and not event.is_command_or_control_pressed()
		and not event.alt_pressed
	):
		_filter.grab_focus()
		_filter.insert_text_at_caret(String.chr(event.unicode))
		_narrow(_filter.text)
	else:
		return
	get_viewport().set_input_as_handled()


func _leave() -> void:
	_publish.disabled = true
	back.emit()


func _turn(button: Button, direction: int) -> void:
	if button.is_visible_in_tree():
		page_requested.emit(_offset + direction * PAGE_SIZE)


func _build_page() -> void:
	caption(_page, "COMMUNITY LIBRARY", Rect2(80, 178, 408, 54), 42, ICE, true)
	_back = action(_page, "Back", Rect2(499, 184, 96, 44), 19)
	_back.pressed.connect(_leave)
	_filter = field(_page, "Filter this page", Rect2(80, 239, 515, 42), 160)
	_filter.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_filter.clear_button_enabled = true
	_filter.add_theme_color_override("font_placeholder_color", MUTED)
	_filter.text_changed.connect(_narrow)
	_filter.text_submitted.connect(_focus_match.unbind(1))
	for state in ["normal", "focus"]:
		_filter.get_theme_stylebox(state).content_margin_left = 16
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_place(_page, _scroll, Rect2(80, 293, 515, 300))
	_rows.size_flags_horizontal = SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", 0)
	_scroll.add_child(_rows)
	_empty = caption(_page, "", Rect2(81, 315, 514, 100), 20, MUTED)
	_range = caption(_page, "", Rect2(81, 600, 220, 44), 18, MUTED)
	_previous = action(_page, "Previous", Rect2(332, 600, 134, 44), 19)
	_previous.pressed.connect(_turn.bind(_previous, -1))
	_next = action(_page, "Next", Rect2(479, 600, 116, 44), 19)
	_next.pressed.connect(_turn.bind(_next, 1))


func _add_row(offer: Dictionary, duplicate: bool) -> void:
	var row := action(_rows, offer.title, Rect2(), 20)
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.clip_text = true
	row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.custom_minimum_size.y = 60
	row.pressed.connect(download_requested.emit.bind(offer))
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var style := row.get_theme_stylebox(state) as StyleBoxFlat
		style.content_margin_left = 16
		style.content_margin_right = 142
		style.content_margin_bottom = 21
		style.border_width_bottom = 1
		style.border_color = Color(MUTED, 0.16)
		if state == "focus":
			style.border_color = SIGNAL
			style.border_width_left = 3
			style.bg_color = Color(SIGNAL, 0.08)
		elif state != "normal":
			style.bg_color = Color(ICE, 0.08 if state == "hover" else 0.22)
	var tier := str(offer.map_id).trim_prefix("full.").capitalize()
	var details := (
		"%s    ·    %s    ·    %s"
		% [tier, clock_text(offer.duration_ms), String.humanize_size(offer.size)]
	)
	var identity := "    ·    #" + str(offer.digest).left(8)
	row.tooltip_text = "Download %s\n%s%s" % [offer.title, details, identity]
	caption(row, details + (identity if duplicate else ""), Rect2(16, 30, 351, 24), 15, MUTED)
	row.accessibility_name = row.tooltip_text
	row.add_child(DownloadMark.new())


func _narrow(query: String) -> void:
	var term := query.strip_edges()
	var matches := 0
	for row: Button in _rows.get_children():
		row.visible = row.text.containsn(term) or term.is_empty()
		matches += int(row.visible)
	_empty.visible = matches == 0
	_empty.text = (
		"No public maps yet.\nYou can choose to share a map after importing it."
		if _rows.get_child_count() == 0
		else "No matches on this page."
	)
	_scroll.scroll_vertical = 0


func _focus_match() -> void:
	for row: Button in _rows.get_children():
		if row.visible:
			row.grab_focus()
			return


func _build_permission() -> void:
	caption(_permission, "IMPORT COMPLETE", Rect2(80, 178, 515, 54), 38, SIGNAL, true)
	_title = caption(_permission, "", Rect2(80, 232, 515, 82), 28)
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title.max_lines_visible = 2
	_title.mouse_filter = MOUSE_FILTER_PASS
	caption(
		_permission,
		"Saved on this device. Nothing has been uploaded.",
		Rect2(81, 315, 515, 38),
		18,
		MUTED
	)
	_private = action(_permission, "Keep private", Rect2(80, 362, 240, 58), 22, true)
	_private.pressed.connect(_leave)
	caption(_permission, "Community library", Rect2(81, 453, 515, 40), 23)
	var consent := caption(
		_permission,
		(
			"By sharing, I confirm I have permission to make\n"
			+ "all maps and audio in this import public.\n"
			+ "Anyone can download and keep a copy."
		),
		Rect2(81, 494, 515, 84),
		18
	)
	consent.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_publish = action(_permission, "Share publicly", Rect2(80, 587, 240, 52), 21)
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var style := _publish.get_theme_stylebox(state) as StyleBoxFlat
		style.set_border_width_all(2 if state == "focus" else 1)
		style.border_color = MUTED
		style.corner_radius_top_left = 32
		style.corner_radius_bottom_right = 32
		style.corner_radius_top_right = 4
		style.corner_radius_bottom_left = 4
		if state in ["hover", "pressed", "hover_pressed"]:
			style.bg_color = Color(SIGNAL, 0.1 if state == "hover" else 0.23)
	_publish.accessibility_description = consent.text
	_publish.visibility_changed.connect(func() -> void: _publish.disabled = true)
	_publish.pressed.connect(_share)


func _share() -> void:
	if _publish.is_visible_in_tree() and not _publish.disabled:
		_publish.disabled = true
		publish_requested.emit()


func _build_status() -> void:
	caption(_status, "COMMUNITY LIBRARY", Rect2(80, 178, 515, 54), 42, ICE, true)
	_message = caption(_status, "", Rect2(81, 254, 514, 240), 24)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_return = action(_status, "", Rect2(80, 534, 224, 58), 22, true)
	_return.pressed.connect(_leave)


class DownloadMark:
	extends Control

	var _button: Button
	var _tween: Tween
	var _reveal_amount := 0.0:
		set(value):
			_reveal_amount = value
			queue_redraw()

	func _ready() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE
		_button = get_parent()
		_button.mouse_entered.connect(_reveal)
		_button.mouse_exited.connect(_reveal)
		_button.focus_entered.connect(_reveal)
		_button.focus_exited.connect(_reveal)
		_button.resized.connect(_place_mark)
		_place_mark()

	func _place_mark() -> void:
		position = Vector2(_button.size.x - 30, 30)

	func _reveal() -> void:
		if _tween:
			_tween.kill()
		var active := _button.has_focus() or _button.is_hovered()
		_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_tween.tween_property(self, "_reveal_amount", float(active), 0.14)

	func _draw() -> void:
		var ink := MUTED.lerp(SIGNAL, _reveal_amount)
		var label := Vector2(-96 - 8 * _reveal_amount, 6)
		draw_string(
			get_theme_default_font(),
			label,
			"Download",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			17,
			Color(ink, _reveal_amount)
		)
		draw_line(Vector2(0, -10), Vector2(0, 4), ink, 2, true)
		draw_polyline([Vector2(-6, -2), Vector2(0, 4), Vector2(6, -2)], ink, 2, true)
		draw_line(Vector2(-8, 9), Vector2(8, 9), ink, 2, true)
