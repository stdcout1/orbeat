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
	_press(tree, KEY_ENTER)
	assert_true(_button(menu, "START").has_focus())
	assert_eq(entered, [])
	_press(tree, KEY_ENTER)
	_press(tree, KEY_ESCAPE)
	assert_true(_button(menu, "PLAY").has_focus())
	_press(tree, KEY_DOWN)
	assert_true(_button(menu, "Multiplayer").has_focus())
	_press(tree, KEY_ENTER)
	assert_true(_button(menu, "Find a rival").has_focus())
	assert_false(_button(menu, "Practice").is_visible_in_tree())
	_press(tree, KEY_ENTER)
	_press(tree, KEY_RIGHT)
	_press(tree, KEY_ENTER)
	assert_true(_button(menu, "Join").is_visible_in_tree())
	_press(tree, KEY_ESCAPE)
	assert_true(_button(menu, "Race a friend").has_focus())
	_press(tree, KEY_ESCAPE)
	assert_true(_button(menu, "Multiplayer").has_focus())
	_press(tree, KEY_ENTER)
	_press(tree, KEY_TAB)
	_press(tree, KEY_ENTER)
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
		assert_false(b.is_visible_in_tree(), "a final K or L press must not forfeit")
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
	_press(tree, KEY_ENTER)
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
	assert_true(_button(menu, "Start").has_focus())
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
	menu.show_setup()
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
	assert_false(_button(menu, "Play").disabled)
	_press(tree, KEY_ENTER)
	assert_true(_button(menu, "Start").disabled)
	assert_true(_button(menu, "Practice").disabled)
	assert_true(_button(menu, "Preview").disabled)
	assert_true(_button(menu, "Maps").disabled)
	assert_true(_button(menu, "+ Import").has_focus())
	menu.set_tracks([_entry("Guest", "guest", ["full.easy", "full.expert"])], 0)
	_press(tree, KEY_TAB)
	assert_true(_button(menu, "Easy").has_focus())
	_press(tree, KEY_TAB)
	assert_true(_button(menu, "Expert").has_focus())
	_press(tree, KEY_ESCAPE)
	_press(tree, KEY_TAB)
	_press(tree, KEY_ENTER)
	assert_true(_button(menu, "Race a friend").has_focus())
	_press(tree, KEY_ENTER)
	assert_false(_button(menu, "Join").disabled)
	assert_true(_button(menu, "Host").disabled)
	menu.free()


func test_library_is_only_on_home_and_the_song_title_opens_local_maps() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var menu := _menu_with_map(tree)
	var visible := []
	for button: Button in menu.find_children("*", "Button", true, false):
		if button.is_visible_in_tree():
			visible.append(button.text)
	assert_eq(visible, ["PLAY", "MULTIPLAYER", "LIBRARY"])
	assert_true(_button(menu, "Play").has_focus())
	var library := _button(menu, "Library")
	var visits := []
	menu.community_requested.connect(func() -> void: visits.append("library"))
	_press(tree, KEY_DOWN)
	_press(tree, KEY_DOWN)
	assert_true(library.has_focus())
	_press(tree, KEY_ENTER)
	_click(tree, Vector2(323, 553))
	assert_eq(visits, ["library", "library"])
	_click(tree, Vector2(323, 341))
	assert_false(library.is_visible_in_tree())
	assert_true(_button(menu, "Start").has_focus())
	_click(tree, Vector2(120, 264))
	assert_true(_button(menu, "Guest song").has_focus())
	_press(tree, KEY_ESCAPE)
	assert_true(_button(menu, "Maps").has_focus())
	_click(tree, Vector2(128, 203))
	assert_true(_button(menu, "Play").has_focus())
	_click(tree, Vector2(323, 460))
	assert_false(library.is_visible_in_tree())
	assert_true(_button(menu, "Find a rival").has_focus())
	_click(tree, Vector2(468, 555))
	assert_false(library.is_visible_in_tree())
	assert_true(_button(menu, "Join").is_visible_in_tree())
	menu.free()


func test_community_back_restores_home_focus_but_import_returns_to_the_same_setup() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var menu := _menu_with_map(tree)
	var community := CommunityLibrary.new()
	tree.root.add_child(community)
	var songs := SongLibrary.new()
	community.connect_menu(menu, songs, Callable())
	menu.hide()
	community.shelf.show_page([], 0, 0)
	_press(tree, KEY_ESCAPE)
	assert_true(_button(menu, "Library").has_focus())
	menu.hide()
	community.shelf.show_notice("Offline")
	_press(tree, KEY_ENTER)
	assert_true(_button(menu, "Library").has_focus())
	_button(menu, "Multiplayer").pressed.emit()
	var course := SongLibrary.Course.new()
	course.title = "Guest song"
	community.imported(course)
	_press(tree, KEY_ENTER)
	assert_true(_button(menu, "Find a rival").has_focus())
	_button(menu, "Race a friend").pressed.emit()
	menu.set_shareable(true)
	var share := menu.find_children("*", "CheckBox", true, false)[0] as CheckBox
	share.button_pressed = true
	community.imported(course)
	_press(tree, KEY_ESCAPE)
	assert_true(_button(menu, "Join").is_visible_in_tree())
	assert_false(share.button_pressed)
	community.free()
	songs.free()
	menu.free()


func test_preview_stops_before_pickers_selection_changes_navigation_and_start() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var menu := _menu_with_map(tree)
	var events := []
	menu.preview_requested.connect(menu.set_previewing.bind(true))
	menu.preview_stopped.connect(func() -> void: events.append("stop"))
	menu.import_requested.connect(func() -> void: events.append("import"))
	menu.select_map.connect(func(tier: String) -> void: events.append(tier))
	menu.enter.connect(
		func(mode: String, _pilot: String, _code: String) -> void: events.append(mode)
	)
	menu.show_setup()
	_press(tree, KEY_RIGHT)
	assert_true(_button(menu, "Practice").has_focus())
	_press(tree, KEY_RIGHT)
	_press(tree, KEY_ENTER)
	assert_true(_button(menu, "Stop preview").has_focus())
	_press(tree, KEY_ENTER)
	assert_eq(events, ["stop"])
	_press(tree, KEY_ENTER)
	menu.set_previewing(false)
	assert_true(_button(menu, "Preview").has_focus())
	assert_eq(events, ["stop"])
	for button in ["+ Import", "Expert", "Start", "Practice"]:
		_button(menu, "Preview").pressed.emit()
		_button(menu, button).pressed.emit()
	assert_eq(
		events, ["stop", "stop", "import", "stop", "expert", "stop", "solo", "stop", "practice"]
	)
	events.clear()
	_button(menu, "Preview").pressed.emit()
	_button(menu, "Maps").pressed.emit()
	_press(tree, KEY_ESCAPE)
	_button(menu, "Preview").pressed.emit()
	menu.set_chart(ChartMap.new(), 2000)
	_button(menu, "Preview").pressed.emit()
	_press(tree, KEY_ESCAPE)
	menu.show_setup()
	_button(menu, "Preview").pressed.emit()
	menu.hide()
	assert_eq(events, ["stop", "stop", "stop", "stop"])
	menu.free()


func test_import_and_track_changes_clear_private_consent_even_before_a_chart_loads() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var menu := _menu_with_map(tree)
	menu.set_shareable(true)
	_button(menu, "Multiplayer").pressed.emit()
	_button(menu, "Race a friend").pressed.emit()
	var share := menu.find_children("*", "CheckBox", true, false)[0] as CheckBox
	assert_true(share.is_visible_in_tree())
	assert_false(share.button_pressed)
	for action in ["+ Import", "Expert"]:
		share.button_pressed = true
		_button(menu, action).pressed.emit()
		assert_false(share.button_pressed)
	share.button_pressed = true
	var title := "Long map title ".repeat(10)
	menu.set_tracks([_entry(title, "second", ["full.easy"])], 0)
	assert_false(share.button_pressed)
	assert_true(_button(menu, "Maps").tooltip_text.begins_with(title))
	assert_true(_button(menu, "Expert").disabled)
	share.button_pressed = true
	menu.show_setup("Imported")
	assert_false(share.button_pressed)
	assert_true(_button(menu, "Start").has_focus())
	menu.free()


func _menu_with_map(tree: SceneTree) -> LaunchMenu:
	var menu := LaunchMenu.new()
	tree.root.add_child(menu)
	menu.configure_pilot("Lyra")
	menu.set_tracks([_entry("Guest song", "guest", ["full.easy", "full.expert"])], 0)
	var chart := ChartMap.new()
	chart.tier = "easy"
	menu.set_chart(chart, 45000)
	menu.show_menu()
	return menu


func _click(tree: SceneTree, at: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = at
	tree.root.push_input(motion, true)
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = at
		event.pressed = down
		tree.root.push_input(event, true)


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
