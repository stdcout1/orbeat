extends TestCase

var _menu: LaunchMenu
var _tree := Engine.get_main_loop() as SceneTree
var _events := []


func before_each() -> void:
	_menu = LaunchMenu.new()
	_tree.root.add_child(_menu)
	_menu.configure_pilot("Sola")
	_menu.enter.connect(
		func(mode: String, pilot: String, code: String) -> void: _events.append([mode, pilot, code])
	)
	_menu.download.connect(func() -> void: _events.append("download"))
	_menu.approve.connect(func(id: int) -> void: _events.append(id))
	_menu.launch.connect(func() -> void: _events.append("launch"))
	_menu.back.connect(func() -> void: _events.append("back"))


func after_each() -> void:
	_menu.free()


func test_join_with_no_local_map_by_keyboard() -> void:
	_menu.set_tracks([], 0)
	_menu.set_chart(null, 0)
	_menu.show_menu()
	_press("MULTIPLAYER")
	_press("Race a friend")
	assert_true(_button("Host").disabled)
	var field := _tree.root.gui_get_focus_owner() as LineEdit
	assert_eq(field.placeholder_text, "Room code")
	field.text = "ab34cd"
	_key(KEY_ENTER)
	assert_eq(_events, [["join", "Sola", "AB34CD"]])


func test_share_is_opt_in_per_room_and_per_selection() -> void:
	var source := LibraryPackage.new()
	source.package = M2mPackage.new()
	source.package.title = "Night flight"
	source.map_ids = ["full.easy"]
	_menu.set_tracks([SongLibrary.Entry.new("local", source)], 0)
	var chart := ChartMap.new()
	chart.tier = "easy"
	_menu.set_chart(chart, 10000)
	_menu.show_menu()
	_press("MULTIPLAYER")
	_press("Race a friend")
	var share := _menu.find_children("*", "CheckBox", true, false)[0] as CheckBox
	assert_false(share.is_visible_in_tree())
	_menu.set_shareable(true)
	assert_true(share.is_visible_in_tree())
	_press("Host")
	_press(share.text)
	_press("Host")
	assert_false(share.button_pressed)
	_press(share.text)
	_menu.set_chart(chart, 10000)
	_menu.set_shareable(true)
	assert_false(share.button_pressed)
	_press(share.text)
	_press("Maps")
	_key(KEY_ESCAPE)
	assert_true(_button("Easy").button_pressed)
	assert_false(share.button_pressed)
	_press(share.text)
	_key(KEY_ESCAPE)
	_press("Find a rival")
	_press("Race a friend")
	_press("Host")
	assert_eq(
		_events,
		[
			["create", "Sola", ""],
			["share", "Sola", ""],
			["queue", "Sola", ""],
			["create", "Sola", ""]
		]
	)


func test_host_approves_one_asking_seat_per_press_and_launches_only_when_all_ready() -> void:
	var data := _room()
	_menu.show_room(data, "Ready", false)
	assert_true(_button("Launch").disabled)
	data.seats.append(_seat(12, false, true))
	data.seats.append(_seat(3, false, true))
	_menu.show_room(data, "Ready", false)
	assert_true(_button("Launch").disabled)
	assert_true(_labels().has("HOST   YOU"))
	assert_true(_labels().has("Asking"))
	_key(KEY_TAB)
	assert_eq(_tree.root.gui_get_focus_owner(), _button("Approve #3   Sola"))
	_key(KEY_ENTER)
	_menu.show_room(data, "Uploading 52%", false)
	assert_true(_button("Approve #3   Sola").disabled)
	assert_eq(_events, [3])
	data.seats[2].asking = false
	_menu.show_room(data, "Ready", false)
	_press("Approve #12   Sola")
	data.seats[1].asking = false
	data.seats[1].loaded = true
	data.seats[2].loaded = true
	data.seats[0].loaded = false
	_menu.show_room(data, "Preparing", false)
	assert_true(_button("Launch").disabled)
	data.seats[0].loaded = true
	_menu.show_room(data, "Ready", false)
	_press("Launch")
	assert_eq(_events, [3, 12, "launch"])


func test_guest_consent_transfer_progress_and_leave() -> void:
	var data := _room()
	data.id = 1
	data.seats.append(_seat(1, false))
	_menu.show_room(data, "Map not found", true)
	assert_eq(_button("Launch"), null)
	assert_true(_labels().has("HOST"))
	assert_true(_labels().has("YOU"))
	assert_true(_labels().has(data.code))
	assert_true(_labels().has(data.offer.title))
	assert_true("Expert" in " ".join(_labels()))
	assert_true("MiB" in " ".join(_labels()))
	_press("Download and save")
	_menu.show_room(data, "Downloading 52%", false)
	assert_eq(_button("Download and save"), null)
	assert_true(_labels().has("Downloading 52%"))
	_press("Leave")
	assert_eq(_events, ["download", "back"])
	_menu.show_status("Finish", "Waiting", "", "")
	assert_eq(_button("Leave"), null)


func test_full_room_and_named_standings_ties_and_dnf() -> void:
	var data := _room()
	var rows := [{"id": 0, "mm": 1000, "dnf": false}]
	for i in range(1, 16):
		var seat := _seat(i, true)
		seat.name = "Pilot%d" % i
		data.seats.append(seat)
		rows.append({"id": i, "mm": 2000 if i < 3 else i, "dnf": i == 9})
	_menu.show_room(data, "Ready", false)
	assert_true(_labels().has("16 / 16"))
	assert_true(_labels().has("Pilot15"))
	_menu.show_places("Finish", 3, 0, data.seats, rows, "15 hits")
	var labels := _labels()
	assert_true(labels.has("#3 / 16"))
	assert_true(labels.has("15 hits"))
	assert_eq(labels.count("1"), 2)
	assert_false(labels.has("2"))
	assert_true(labels.find("Pilot2") < labels.find("Sola"))
	assert_true(labels.find("Sola") < labels.find("Pilot15"))
	assert_true(labels.find("Pilot15") < labels.find("Pilot9"))
	assert_true(labels.has("DNF"))
	assert_true(_button("Back to menu").has_focus())
	_key(KEY_ENTER)
	assert_eq(_events, ["back"])


func _room() -> Dictionary:
	return {
		"id": 0,
		"host": 0,
		"code": "AB34CD",
		"seats": [_seat(0, true)],
		"offer":
		{
			"title": "A long title for a song ".repeat(8).left(160),
			"map_id": "full.expert",
			"duration_ms": 120000,
			"size": 4194304,
		}
	}


func _seat(id: int, loaded: bool, asking := false) -> Dictionary:
	return {"id": id, "name": "Sola", "hue": 20 * id, "loaded": loaded, "asking": asking}


func _labels() -> PackedStringArray:
	var labels := PackedStringArray()
	for label: Label in _menu.find_children("*", "Label", true, false):
		if label.is_visible_in_tree():
			labels.append(label.text)
	return labels


func _button(text: String) -> Button:
	for button: Button in _menu.find_children("*", "Button", true, false):
		if button.text == text and button.is_visible_in_tree():
			return button
	return null


func _press(text: String) -> void:
	_button(text).grab_focus()
	_key(KEY_ENTER)


func _key(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = down
		_tree.root.push_input(event)
