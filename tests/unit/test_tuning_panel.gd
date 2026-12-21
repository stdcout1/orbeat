extends TestCase


func test_tuning_panel_edits_the_selected_orb() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var panel := TuningPanel.new()
	var left := OrbParams.new()
	var right := OrbParams.new()
	left.radius = 1.2
	right.radius = 1.1
	panel.presets = [left, right]
	tree.root.add_child(panel)

	assert_false(panel.visible, "the tuning panel should start hidden")
	var toggle := InputEventKey.new()
	toggle.keycode = KEY_F1
	toggle.pressed = true
	tree.root.push_input(toggle)
	assert_true(panel.visible, "F1 should show the tuning panel")

	var range_count := 0
	for property in left.get_property_list():
		if (
			property.type == TYPE_FLOAT
			and property.hint == PROPERTY_HINT_RANGE
			and (property.usage & PROPERTY_USAGE_DEFAULT) == PROPERTY_USAGE_DEFAULT
		):
			range_count += 1
	var sliders := panel.find_children("*", "HSlider", true, false)
	assert_eq(sliders.size(), range_count, "one slider per exported ranged float")

	var radius_slider: HSlider
	for slider: HSlider in sliders:
		if is_equal_approx(slider.value, 1.2):
			radius_slider = slider
			break
	assert_true(radius_slider != null, "the panel should show Orb A's radius")
	if radius_slider != null:
		var selector := panel.find_children("*", "OptionButton", true, false)[0] as OptionButton
		selector.select(1)
		selector.item_selected.emit(1)
		assert_almost_eq(radius_slider.value, 1.1)
		radius_slider.value = 1.4
		assert_almost_eq(right.radius, 1.4)
		assert_almost_eq(left.radius, 1.2)
		right.radius = 1.35
		assert_almost_eq(radius_slider.value, 1.35)
	panel.free()
