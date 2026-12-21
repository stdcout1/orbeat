class_name LaunchLibrary
extends FlightConsole

signal selected(index: int)
signal canceled

var _heading: Label
var _filter: LineEdit
var _scroll := ScrollContainer.new()
var _rows := VBoxContainer.new()
var _group := ButtonGroup.new()
var _entries: Array[SongLibrary.Entry]


func _ready() -> void:
	super()
	_heading = caption(self, "", Rect2(80, 186, 395, 58), 32)
	_filter = field(self, "Type to find a map", Rect2(80, 245, 510, 40), 100)
	_filter.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_filter.clear_button_enabled = true
	_filter.text_changed.connect(_narrow)
	_filter.text_submitted.connect(_pick_first.unbind(1))
	action(self, "Back", Rect2(501, 193, 84, 42), 19).pressed.connect(canceled.emit)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_place(self, _scroll, Rect2(80, 300, 510, 331))
	_rows.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(_rows)
	caption(
		self,
		"Up / Down to browse     Enter to select     Esc to go back",
		Rect2(80, 640, 560, 40),
		16,
		MUTED
	)


func set_tracks(entries: Array[SongLibrary.Entry], index: int) -> void:
	if not is_same(_entries, entries):
		_entries = entries
		_heading.text = "Map library   ·   %d" % entries.size()
		for child in _rows.get_children():
			child.free()
		var counts := {}
		for entry in entries:
			counts[entry.title] = counts.get(entry.title, 0) + 1
		for i in entries.size():
			_add_row(entries[i], i, counts[entries[i].title] > 1)
	if not entries.is_empty():
		_rows.get_child(index).button_pressed = true


func _first_match() -> Button:
	for row: Button in _rows.get_children():
		if row.visible:
			return row
	return null


func _narrow(query: String) -> void:
	var matches := 0
	var term := query.strip_edges()
	for row: Button in _rows.get_children():
		row.visible = term.is_empty() or row.text.containsn(term)
		matches += int(row.visible)
	_heading.text = "Map library   ·   %d" % matches if matches else "No matching maps"
	_scroll.scroll_vertical = 0


func _pick_first() -> void:
	var row := _first_match()
	if row:
		row.pressed.emit()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed:
		return
	if _filter.has_focus():
		if event.is_action_pressed("ui_down") and _first_match():
			_first_match().grab_focus()
			get_viewport().set_input_as_handled()
	elif event.unicode > 32 and not event.is_command_or_control_pressed() and not event.alt_pressed:
		_filter.grab_focus()
		_filter.insert_text_at_caret(String.chr(event.unicode))
		_narrow(_filter.text)
		get_viewport().set_input_as_handled()


func open() -> void:
	_filter.clear()
	_narrow("")
	show()
	_group.get_pressed_button().grab_focus()
	# On first open the hidden rows have not had a layout pass yet.
	await get_tree().process_frame
	var current := _group.get_pressed_button()
	if current and current.has_focus():
		_scroll.ensure_control_visible(current)


func _add_row(entry: SongLibrary.Entry, index: int, duplicate: bool) -> void:
	var row := action(_rows, entry.title, Rect2(), 21)
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.clip_text = true
	row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.custom_minimum_size.y = 66
	row.toggle_mode = true
	row.button_group = _group
	row.pressed.connect(selected.emit.bind(index))
	for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var style := row.get_theme_stylebox(state) as StyleBoxFlat
		style.content_margin_left = 17
		style.content_margin_bottom = 23
		style.content_margin_right = 12
		style.border_width_bottom = 0
		if state in ["hover", "hover_pressed", "focus"]:
			style.bg_color = Color(ICE, 0.09)
		if state in ["pressed", "hover_pressed", "focus"]:
			style.border_width_left = 3
	var source := "Built in" if entry.package_dir == SongLibrary.BUILTIN else "Imported"
	if duplicate and entry.package_dir != SongLibrary.BUILTIN:
		source += "  #" + entry.package_dir.get_file().left(6)
	var tiers := PackedStringArray()
	for id in entry.map_ids:
		tiers.append(id.trim_prefix("full.").capitalize())
	var detail := source + "     ·     " + "   ".join(tiers)
	caption(row, detail, Rect2(17, 34, 460, 24), 15, MUTED)
	row.tooltip_text = entry.title + "\n" + detail
