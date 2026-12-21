class_name TuningPanel
extends CanvasLayer

var presets: Array[OrbParams] = []

var _selected := 0
var _sliders: Dictionary[StringName, HSlider] = {}
var _values: Dictionary[StringName, Label] = {}


func _ready() -> void:
	layer = 10
	hide()
	var panel := PanelContainer.new()
	panel.position = Vector2(20.0, 20.0)
	add_child(panel)

	var margin := MarginContainer.new()
	for side in [&"margin_left", &"margin_top", &"margin_right", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 14)
	panel.add_child(margin)

	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 8)
	margin.add_child(rows)

	var selector := OptionButton.new()
	for i in presets.size():
		selector.add_item("Orb %s" % char(65 + i))
		presets[i].changed.connect(_refresh)
	selector.item_selected.connect(_select_orb)
	rows.add_child(selector)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override(&"h_separation", 14)
	grid.add_theme_constant_override(&"v_separation", 6)
	rows.add_child(grid)
	for info in presets[0].get_property_list():
		if (
			info.type == TYPE_FLOAT
			and info.hint == PROPERTY_HINT_RANGE
			and (info.usage & PROPERTY_USAGE_DEFAULT) == PROPERTY_USAGE_DEFAULT
		):
			_add_slider(grid, info.name, info.hint_string)
	_refresh()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_F1:
		visible = not visible
	elif key.ctrl_pressed and key.keycode == KEY_S:
		_save_presets()
	else:
		return
	get_viewport().set_input_as_handled()


func _add_slider(grid: GridContainer, property: StringName, range_hint: String) -> void:
	var limits := range_hint.split(",")
	var title := Label.new()
	title.text = String(property).capitalize()
	grid.add_child(title)

	var slider := HSlider.new()
	slider.min_value = limits[0].to_float()
	slider.max_value = limits[1].to_float()
	slider.step = limits[2].to_float()
	slider.custom_minimum_size.x = 190.0
	slider.value_changed.connect(_edit_param.bind(property))
	grid.add_child(slider)
	_sliders[property] = slider

	var value := Label.new()
	value.custom_minimum_size.x = 50.0
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grid.add_child(value)
	_values[property] = value


func _select_orb(index: int) -> void:
	_selected = index
	_refresh()


func _edit_param(value: float, property: StringName) -> void:
	presets[_selected].set(property, value)


func _refresh() -> void:
	for property: StringName in _sliders:
		var value: float = presets[_selected].get(property)
		_sliders[property].set_value_no_signal(value)
		_values[property].text = String.num(value, 3)


func _save_presets() -> void:
	var saved := true
	for preset in presets:
		var path := preset.resource_path
		var error := ResourceSaver.save(preset, path)
		if error != OK:
			push_warning("Could not save %s: %s" % [path, error_string(error)])
			saved = false
	if saved:
		print("Orb presets saved")
