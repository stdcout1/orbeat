extends TestCase


func test_menu_restricts_missing_tiers_and_reports_the_actual_friend_mode() -> void:
	var menu := LaunchMenu.new()
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(menu)
	var entered := []
	menu.enter.connect(
		func(mode: String, pilot: String, code: String) -> void: entered.append([mode, pilot, code])
	)
	var chart := ChartMap.new()
	chart.tier = "easy"
	menu.set_tracks([_entry("Guest song", "guest", ["full.easy", "full.expert"])], 0)
	menu.set_chart(chart, 70000)
	menu.configure_pilot("Test_Pilot")
	menu.show_menu()
	assert_true(_button(menu, "NORMAL").disabled)
	assert_true(_button(menu, "EASY").button_pressed)
	_button(menu, "PLAY").pressed.emit()
	_button(menu, "FIND A RIVAL").pressed.emit()
	_button(menu, "RACE A FRIEND").pressed.emit()
	_press(tree, KEY_ESCAPE)
	assert_true(_button(menu, "PLAY").has_focus())
	_button(menu, "RACE A FRIEND").pressed.emit()
	_button(menu, "HOST").pressed.emit()
	_button(menu, "JOIN").pressed.emit()
	assert_eq(entered.size(), 3, "a blank code is not a lobby")
	for field: LineEdit in menu.find_children("*", "LineEdit", true, false):
		if field.placeholder_text == "Room code":
			field.text = "ab34cd"
	_button(menu, "JOIN").pressed.emit()
	assert_eq(
		entered,
		[
			["solo", "Test_Pilot", ""],
			["queue", "Test_Pilot", ""],
			["create", "Test_Pilot", ""],
			["join", "Test_Pilot", "AB34CD"],
		]
	)
	menu.show_status("Waiting for friend", "AB34CD", "Guest song")
	assert_false(_button(menu, "JOIN").is_visible_in_tree())
	assert_true(_button(menu, "CANCEL").is_visible_in_tree())
	menu.show_status("Finish", "Waiting", "", "")
	for b: Button in menu.find_children("*", "Button", true, false):
		assert_false(b.is_visible_in_tree(), "a final Space press must not forfeit")
	menu.show_status("You win", "5000 m", "", "Back to menu")
	assert_true(_button(menu, "BACK TO MENU").has_focus())
	menu.free()


func test_keyboard_can_browse_cancel_and_then_choose_a_duplicate_in_a_long_library() -> void:
	var menu := LaunchMenu.new()
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(menu)
	var tracks: Array[SongLibrary.Entry] = []
	for i in 20:
		tracks.append(_entry("Track %d" % i, str(i), ["full.easy"]))
	tracks.append(_entry("Same name", "first", ["full.easy"]))
	tracks.append(_entry("Same name", "second", ["full.easy"]))
	var selected := []
	menu.select_song.connect(func(index: int) -> void: selected.append(index))
	menu.set_tracks(tracks, 21)
	var chart := ChartMap.new()
	chart.tier = "easy"
	menu.set_chart(chart, 45000)
	menu.show_menu()
	assert_true(_button(menu, "Play").has_focus())
	_press(tree, KEY_TAB)
	assert_true(_button(menu, "Maps").has_focus())
	_press(tree, KEY_ENTER)
	await tree.process_frame
	await tree.process_frame
	var last := tree.root.gui_get_focus_owner() as Button
	var list := menu.find_children("*", "ScrollContainer", true, false)[0] as ScrollContainer
	assert_true(list.get_global_rect().encloses(last.get_global_rect()))
	assert_eq(last.text, "Same name")
	_press(tree, KEY_UP)
	var other := tree.root.gui_get_focus_owner() as Button
	assert_eq(other.text, "Same name")
	assert_true(last.tooltip_text != other.tooltip_text)
	_press(tree, KEY_ESCAPE)
	assert_eq(selected, [])
	assert_true(_button(menu, "Maps").has_focus())
	_press(tree, KEY_ENTER)
	assert_true(last.has_focus())
	_press(tree, KEY_UP)
	_press(tree, KEY_ENTER)
	assert_eq(selected, [20])
	assert_true(_button(menu, "Play").has_focus())
	menu.free()


func test_type_to_find_preserves_the_original_index_and_escape_restores_all_rows() -> void:
	var menu := LaunchMenu.new()
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(menu)
	var selected := []
	menu.select_song.connect(func(index: int) -> void: selected.append(index))
	menu.set_tracks(
		[_entry("Palm", "1", ["full.easy"]), _entry("Soft rain", "2", ["full.easy"])], 0
	)
	menu.set_chart(ChartMap.new(), 1000)
	menu.show_menu()
	_button(menu, "Maps").pressed.emit()
	var event := InputEventKey.new()
	event.keycode = KEY_R
	event.unicode = 114
	event.pressed = true
	tree.root.push_input(event)
	assert_false(_button(menu, "Palm").is_visible_in_tree())
	assert_true(_button(menu, "Soft rain").is_visible_in_tree())
	_press(tree, KEY_ESCAPE)
	assert_true(_button(menu, "Maps").has_focus())
	_press(tree, KEY_ENTER)
	assert_true(_button(menu, "Palm").has_focus())
	assert_true(_button(menu, "Palm").is_visible_in_tree())
	assert_true(_button(menu, "Soft rain").is_visible_in_tree())
	tree.root.push_input(event)
	_press(tree, KEY_ENTER)
	assert_eq(selected, [1])
	menu.free()


func test_empty_library_offers_import_and_tab_skips_unavailable_tiers() -> void:
	var menu := LaunchMenu.new()
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(menu)
	menu.set_tracks([], 0)
	menu.set_chart(null, 0)
	menu.show_menu()
	assert_true(_button(menu, "Play").disabled)
	assert_true(_button(menu, "Maps").disabled)
	assert_true(_button(menu, "+ Import").has_focus())
	menu.set_tracks([_entry("Guest", "guest", ["full.easy", "full.expert"])], 0)
	_press(tree, KEY_TAB)
	assert_true(_button(menu, "Easy").has_focus())
	_press(tree, KEY_TAB)
	assert_true(_button(menu, "Expert").has_focus())
	menu.free()


func _press(tree: SceneTree, key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = down
		tree.root.push_input(event)


func test_pilot_name_and_song_time() -> void:
	for invalid in ["", "a b", "_/", "abcdefghijklmnopq", "ë"]:
		assert_false(LaunchMenu.valid_name(invalid))
	assert_true(LaunchMenu.valid_name("Violet-7_q"))
	assert_eq(FlightConsole.clock_text(-250.0), "0:00")
	assert_eq(FlightConsole.clock_text(144125.0), "2:24")
	assert_eq(FlightConsole.clock_text(124999.0), "2:04")


func _button(menu: LaunchMenu, label: String) -> Button:
	for b: Button in menu.find_children("*", "Button", true, false):
		if b.text.nocasecmp_to(label) == 0:
			return b
	fail("No button: " + label)
	return null


func _entry(title: String, dir: String, ids: PackedStringArray) -> SongLibrary.Entry:
	var source := LibraryPackage.new()
	source.package = M2mPackage.new()
	source.package.title = title
	source.map_ids = ids
	return SongLibrary.Entry.new(dir, source)
