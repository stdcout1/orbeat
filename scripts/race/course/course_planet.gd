class_name CoursePlanet
extends MeshInstance3D

static var _atmosphere := _sphere(3.6, 64)
static var _moon := _sphere(1.0, 144)

var _plasma := ShaderMaterial.new()
var _lunar := ShaderMaterial.new()
var _powder := ShaderMaterial.new()
var _heat := ShaderMaterial.new()
var _warning := MeshInstance3D.new()


static func _sphere(radius: float, segments: int) -> SphereMesh:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = 2.0 * radius
	sphere.radial_segments = segments
	sphere.rings = segments / 2 - 1
	return sphere


func _init() -> void:
	_plasma.shader = preload("res://scripts/race/course/well.gdshader")
	_lunar.shader = preload("res://scripts/race/course/lunar.gdshader")
	_lunar.render_priority = -1
	_powder.shader = preload("res://scripts/race/course/powder.gdshader")
	_lunar.next_pass = _powder
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_heat.shader = preload("res://scripts/race/course/heat.gdshader")
	_heat.set_shader_parameter(&"edge", Crossing.FRONT_EDGE)
	var curtain := QuadMesh.new()
	curtain.size = Vector2(36.0, 32.0)
	_warning.mesh = curtain
	_warning.material_override = _heat
	_warning.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_warning.top_level = true
	add_child(_warning)


func place(
	station: Transform3D,
	_pilot: Transform3D,
	player: Vector3,
	center: Vector2,
	radius: float,
	front: float,
	seconds: float,
	tint: float,
	paired: bool = false
) -> void:
	var at := Vector3(center.x, center.y, 0.0)
	var tilt := Vector3(-0.36, 0.14, 1.2 * tint - 0.6)
	if paired:
		var side := signf(center.x)
		tilt = Vector3(0.2 * side, -side * (0.14 * seconds + 0.36 * (tint - 0.5)), 0.0)
		mesh = _moon
		material_override = _lunar
		_lunar.set_shader_parameter(&"side", side)
		_powder.set_shader_parameter(&"side", side)
		_powder.set_shader_parameter(&"seconds", seconds)
	else:
		mesh = _atmosphere
		material_override = _plasma
		_plasma.set_shader_parameter(&"seed", tint)
		_plasma.set_shader_parameter(&"belt_glow", 0.15 if radius > 2.0 else 0.89)
	transform = station * Transform3D(Basis.from_euler(tilt).scaled(Vector3.ONE * radius), at)
	var surface := _lunar if paired else _plasma
	surface.set_shader_parameter(&"seconds", seconds)
	surface.set_shader_parameter(&"player", player)
	_warning.visible = front != 0.0
	if _warning.visible:
		_warning.transform = station.translated_local(at)
		_heat.set_shader_parameter(&"seconds", seconds)
		_heat.set_shader_parameter(&"center", center)
		_heat.set_shader_parameter(&"front", front)
	show()
