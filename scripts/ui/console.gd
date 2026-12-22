class_name FlightConsole
extends Control

const HEAD := preload("res://scripts/ui/BarlowCondensed-BoldItalic.ttf")
const INK := Color("080813")
const ICE := Color("fffbf4")
const MUTED := Color("b6b3ca")
const SIGNAL := Color("9cf9e7")
const ALERT := Color("ff8b94")


static func clock_text(ms: float) -> String:
	var seconds := floori(maxf(0, ms) / 1000.0)
	return "%d:%02d" % [floori(seconds / 60.0), seconds % 60]


static func pilot_hue(username: String) -> float:
	return float(username.to_lower().hash() % 360) / 360.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _text(
	at: Vector2,
	value: String,
	pixels: int,
	ink := ICE,
	width := -1,
	align := HORIZONTAL_ALIGNMENT_LEFT
) -> void:
	draw_string_outline(HEAD, at, value, align, width, pixels, 6, Color(INK, 0.84 * ink.a))
	draw_string(HEAD, at, value, align, width, pixels, ink)


func caption(
	parent: Control, value: String, box: Rect2, pixels: int, ink := ICE, bold := false
) -> Label:
	var label := Label.new()
	label.text = value
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", ink)
	label.add_theme_font_size_override("font_size", pixels)
	if bold:
		label.add_theme_font_override("font", HEAD)
	_place(parent, label, box)
	return label


func action(parent: Control, value: String, box: Rect2, pixels := 25, primary := false) -> Button:
	var button := Button.new()
	button.text = value
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", pixels)
	button.add_theme_font_override("font", get_theme_default_font())
	for state in ["normal", "pressed", "hover", "hover_pressed", "disabled", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color.TRANSPARENT
		if state in ["pressed", "hover_pressed"]:
			var strength := 0.26 if state == "hover_pressed" else 0.16
			style.bg_color = Color("60c9bb") if primary else Color(SIGNAL, strength)
		elif state == "hover":
			style.bg_color = ICE if primary else Color(ICE, 0.08)
		elif state == "normal" and primary:
			style.bg_color = SIGNAL
		style.set_corner_radius_all(6)
		if primary:
			style.corner_radius_top_left = 40
			style.corner_radius_bottom_right = 40
			style.corner_radius_bottom_left = 4
			style.corner_radius_top_right = 4
			style.corner_detail = 12
		if state == "focus":
			style.border_color = ICE if primary else SIGNAL
			style.set_border_width_all(2)
			style.set_expand_margin_all(4)
		elif not primary and state in ["pressed", "hover_pressed"]:
			style.border_color = SIGNAL
			style.border_width_bottom = 2
		style.set_content_margin_all(0.0)
		button.add_theme_stylebox_override(state, style)
		var key: String = "font_color" if state == "normal" else "font_" + state + "_color"
		var ink := ICE if state in ["normal", "focus"] else SIGNAL
		button.add_theme_color_override(key, INK if primary else ink)
	button.add_theme_color_override("font_disabled_color", Color("86849e"))
	_place(parent, button, box)
	return button


func field(parent: Control, placeholder: String, box: Rect2, count: int) -> LineEdit:
	var edit := LineEdit.new()
	edit.max_length = count
	edit.placeholder_text = placeholder
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.add_theme_font_size_override("font_size", 18)
	for key in ["normal", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(INK, 0.75)
		style.border_color = SIGNAL if key == "focus" else MUTED
		if key == "focus":
			style.set_corner_radius_all(6)
			style.set_border_width_all(2)
		else:
			style.border_width_bottom = 1
		style.set_content_margin_all(5)
		edit.add_theme_stylebox_override(key, style)
	edit.add_theme_color_override("font_color", ICE)
	edit.add_theme_color_override("font_placeholder_color", MUTED)
	edit.add_theme_color_override("caret_color", SIGNAL)
	_place(parent, edit, box)
	return edit


func _place(parent: Control, control: Control, box: Rect2) -> void:
	parent.add_child(control)
	control.position = box.position
	control.size = box.size
