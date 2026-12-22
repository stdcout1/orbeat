class_name LaunchArt
extends FlightConsole

var in_menu := true:
	set(value):
		in_menu = value
		if not value:
			if _entrance:
				_entrance.kill()
			_mark.position.y = 36
		queue_redraw()

var _hue := 0.0
var _mark := TextureRect.new()
var _entrance: Tween


class Cue:
	extends Control

	var _button: Button
	var _motion: Tween

	func _init(button: Button, tint: Color) -> void:
		_button = button
		mouse_filter = MOUSE_FILTER_IGNORE
		self_modulate = tint
		position = Vector2(button.size.x - 84, button.size.y / 2)
		modulate.a = 0.0
		button.add_child(self)
		button.focus_entered.connect(_move)
		button.focus_exited.connect(_move)
		button.mouse_entered.connect(_move)
		button.mouse_exited.connect(_move)
		button.button_down.connect(_move.bind(true))
		button.button_up.connect(_move)

	func _move(down := false) -> void:
		if _motion:
			_motion.kill()
		var active := _button.is_hovered() or _button.has_focus()
		var x := _button.size.x - (60 if active else 84) + (6 if down else 0)
		_motion = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(
			Tween.EASE_OUT
		)
		_motion.tween_property(self, "position:x", x, 0.14)
		_motion.tween_property(self, "modulate:a", 1.0 if active else 0.0, 0.14)

	func _draw() -> void:
		for x in [0, 12]:
			var tip := PackedVector2Array([Vector2(x, -11), Vector2(x + 9, 0), Vector2(x - 3, 11)])
			draw_polyline(tip, Color.WHITE, 4, true)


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
	_mark.texture = preload("res://scripts/ui/wordmark.svg")
	_mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mark.material = ShaderMaterial.new()
	_mark.material.shader = preload("res://scripts/ui/pearl.gdshader")
	_mark.mouse_filter = MOUSE_FILTER_IGNORE
	_place(self, _mark, Rect2(68, 36, 508, 134))


func reveal(panel: Control, home: bool) -> void:
	if _entrance:
		_entrance.kill()
	elif home:
		_mark.position.y = 100
	_entrance = create_tween().set_parallel().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_entrance.tween_property(_mark, "position:y", 100.0 if home else 36.0, 0.10)
	var delay := 0.025 if not home and _mark.position.y > 36 else 0.0
	panel.modulate.a = 0.0
	_entrance.tween_property(panel, "modulate:a", 1.0, 0.14 - delay).set_delay(delay)
	_entrance.tween_property(panel, "position:x", 0.0, 0.14).from(-12.0)


func _draw() -> void:
	if not in_menu:
		return
	var tint := Color.from_hsv(_hue, 0.62, 1.0)
	draw_circle(Vector2(921, 583), 10, Color(tint, 0.42), false, 1.5, true)
	draw_circle(Vector2(921, 583), 6, tint, true, -1.0, true)
	draw_string(
		get_theme_default_font(), Vector2(862, 590), "Pilot", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, ICE
	)
