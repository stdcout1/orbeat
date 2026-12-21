class_name LaunchArt
extends FlightConsole

var in_menu := true:
	set(value):
		in_menu = value
		queue_redraw()

var _hue := 0.0


func paint(hue: float) -> void:
	_hue = hue
	queue_redraw()


func _ready() -> void:
	super()
	var tide := ColorRect.new()
	tide.material = ShaderMaterial.new()
	tide.material.shader = preload("res://scripts/ui/tide.gdshader")
	tide.mouse_filter = MOUSE_FILTER_IGNORE
	tide.show_behind_parent = true
	add_child(tide)
	tide.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var mark := TextureRect.new()
	mark.texture = preload("res://scripts/ui/wordmark.svg")
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.material = ShaderMaterial.new()
	mark.material.shader = preload("res://scripts/ui/pearl.gdshader")
	mark.mouse_filter = MOUSE_FILTER_IGNORE
	_place(self, mark, Rect2(68, 36, 508, 134))


func _draw() -> void:
	if not in_menu:
		return
	var tint := Color.from_hsv(_hue, 0.62, 1.0)
	draw_circle(Vector2(921, 583), 6, tint, true, -1.0, true)
	draw_string(
		get_theme_default_font(), Vector2(862, 590), "Pilot", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, ICE
	)
