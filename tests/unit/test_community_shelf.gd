extends TestCase

var _tree := Engine.get_main_loop() as SceneTree
var _shelf := CommunityShelf.new()
var _events := []


func before_each() -> void:
	_tree.root.add_child(_shelf)
	_shelf.page_requested.connect(func(offset: int) -> void: _events.append(offset))
	_shelf.download_requested.connect(func(offer: Dictionary) -> void: _events.append(offer))
	_shelf.publish_requested.connect(func() -> void: _events.append("publish"))
	_shelf.back.connect(func() -> void: _events.append("back"))
	_shelf.back.connect(_shelf.hide)


func after_each() -> void:
	_shelf.free()


func test_private_by_default_and_public_only_once_per_import() -> void:
	_shelf.show_permission("First")
	assert_true(_button("Keep private").has_focus())
	assert_true("all maps and audio" in _text())
	assert_true("permission" in _text())
	assert_true("keep" in _text())
	_key(KEY_ENTER)
	assert_eq(_events, ["back"])
	_shelf.show_permission("Second")
	_key(KEY_TAB)
	var share := _button("Share publicly")
	assert_true(share.has_focus())
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	share.pressed.emit()
	assert_eq(_events, ["back", "publish"])
	_shelf.show_permission("Third")
	assert_true(_button("Keep private").has_focus())
	assert_false("Second" in _text())
	_key(KEY_DOWN)
	assert_true(share.has_focus())
	_key(KEY_ESCAPE)
	share.pressed.emit()
	assert_eq(_events, ["back", "publish", "back"])


func test_a_public_click_cannot_carry_over_to_a_different_import() -> void:
	_shelf.show_permission("First")
	var at := _button("Share publicly").get_global_rect().get_center()
	_mouse(at, true)
	_shelf.show_permission("[b]" + "Long song title ".repeat(10).left(157))
	_mouse(at, false)
	assert_true("[b]Long song" in _text())
	assert_eq(_events, [])
	_mouse(at, true)
	_mouse(at, false)
	assert_eq(_events, ["publish"])


func test_keyboard_reaches_the_last_row_and_paging_uses_server_offsets() -> void:
	var items := _page()
	_shelf.show_page(items, 0, 25)
	await _tree.process_frame
	await _tree.process_frame
	assert_true(_button(items[0].title).has_focus())
	_key(KEY_LEFT)
	for i in 11:
		_key(KEY_DOWN)
	await _tree.process_frame
	var last := _button(items[-1].title)
	assert_true(last.has_focus())
	var list := _shelf.find_children("*", "ScrollContainer", true, false)[0] as ScrollContainer
	assert_true(list.get_global_rect().encloses(last.get_global_rect()))
	_key(KEY_ENTER)
	_key(KEY_TAB)
	assert_true(_button("Next").has_focus())
	_key(KEY_ENTER)
	assert_eq(_events, [items[-1], 12])
	_shelf.show_page(items, 12, 25)
	_key(KEY_RIGHT)
	_shelf.show_page([_offer("End", 24)], 24, 25)
	_key(KEY_RIGHT)
	_key(KEY_PAGEUP)
	_key(KEY_ESCAPE)
	assert_eq(_events, [items[-1], 12, 24, 12, "back"])


func test_type_to_filter_then_download_the_exact_offer_even_with_duplicate_plain_titles() -> void:
	var first := _offer("[color=red]Quartz[/color]", 1)
	var second := _offer(first.title, 2)
	var other := _offer("Lunar", 0)
	_shelf.show_page([other, first, second] + _page().slice(3), 0, 13)
	await _tree.process_frame
	await _tree.process_frame
	_key(KEY_Q, 113)
	assert_eq(_button(other.title), null)
	var row := _button(first.title)
	assert_true(row != null)
	assert_true("Expert" in _text() and "2:01" in _text() and "MiB" in _text())
	assert_true(first.digest.left(8) in _text() and second.digest.left(8) in _text())
	_key(KEY_RIGHT)
	_key(KEY_ENTER)
	assert_true(row.has_focus())
	_key(KEY_DOWN)
	_key(KEY_ENTER)
	assert_eq(_events, [second])
	_shelf.show_page([other], 12, 13)
	assert_true(_button(other.title).has_focus())
	_key(KEY_Z, 122)
	assert_true("No matches" in _text())
	_key(KEY_ESCAPE)
	assert_eq(_events, [second, "back"])


func test_page_buttons_and_back_do_not_request_unavailable_pages() -> void:
	var items := _page()
	_shelf.show_page(items, 0, 13)
	assert_eq(_button("Previous"), null)
	_click("Next")
	_shelf.show_busy("Loading maps")
	_shelf.show_page([_offer("Last", 12)], 12, 13)
	assert_eq(_button("Next"), null)
	_click("Previous")
	_shelf.show_page(items, 0, 13)
	_click("Back")
	assert_eq(_events, [12, 0, "back"])


func test_enter_cannot_download_a_row_scrolled_out_of_view() -> void:
	var items := _page()
	_shelf.show_page(items, 0, 12)
	await _tree.process_frame
	await _tree.process_frame
	var list := _shelf.find_children("*", "ScrollContainer", true, false)[0] as ScrollContainer
	list.scroll_vertical = 240
	await _tree.process_frame
	_key(KEY_ENTER)
	assert_eq(_events, [])
	await _tree.process_frame
	assert_eq(list.scroll_vertical, 0)
	_key(KEY_ENTER)
	assert_eq(_events, [items[0]])


func test_pointer_download_busy_cancel_and_notice_back_do_not_leak_inputs() -> void:
	var offer := _offer("Sunrise", 7)
	_shelf.show_page([offer], 0, 1)
	await _tree.process_frame
	await _tree.process_frame
	var at := _button(offer.title).get_global_rect().get_center()
	_mouse(at, true)
	_mouse(at, false)
	assert_eq(_events, [offer])
	_shelf.show_busy("Saving 5%")
	_shelf.show_busy("Saving 72%")
	assert_true(_button("Cancel").has_focus())
	assert_true("Saving 72%" in _text())
	_mouse(at, true)
	_mouse(at, false)
	_key(KEY_RIGHT)
	_key(KEY_ESCAPE)
	assert_false(_shelf.visible)
	_key(KEY_ESCAPE)
	_key(KEY_ENTER)
	_key(KEY_S, 115)
	assert_eq(_events, [offer, "back"])
	_shelf.show_notice("[b]Connection closed[/b]")
	assert_true("[b]Connection closed[/b]" in _text())
	assert_true(_button("Back").has_focus())
	_key(KEY_ENTER)
	_shelf.show_page([], 0, 0)
	assert_true("No public maps" in _text())
	assert_true(_button("Back").has_focus())
	_key(KEY_ENTER)
	assert_eq(_events, [offer, "back", "back", "back"])


func _page() -> Array:
	var items := []
	for i in 12:
		items.append(_offer("Track %d" % i, i))
	return items


func _offer(title: String, index: int) -> Dictionary:
	var digest := str(index).sha256_text()
	return {
		"title": title,
		"duration_ms": 121000,
		"map_id": "full.expert",
		"size": 4096000,
		"digest": digest,
		"key": LibraryShare.course_key(digest, "full.expert"),
		"sha256": digest
	}


func _button(text: String) -> Button:
	for button: Button in _shelf.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and button.text == text:
			return button
	return null


func _text() -> String:
	var labels := PackedStringArray()
	for label: Label in _shelf.find_children("*", "Label", true, false):
		if label.is_visible_in_tree():
			labels.append(label.text)
	return " ".join(labels)


func _key(key: Key, unicode := 0) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.unicode = unicode if down else 0
		event.pressed = down
		_tree.root.push_input(event)


func _click(text: String) -> void:
	var at := _button(text).get_global_rect().get_center()
	_mouse(at, true)
	_mouse(at, false)


func _mouse(at: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.position = at
	_tree.root.push_input(event, true)
