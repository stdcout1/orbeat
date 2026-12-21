class_name FlightGate
extends Node3D

const Banks := preload("res://scripts/race/gates/gate_mesh.gd")
const GLASS := preload("res://scripts/race/gates/glass.gdshader")
const SLIT := preload("res://scripts/race/gates/slit.gdshader")
const EYE := preload("res://scripts/race/gates/eye.gdshader")

var _glass: MeshInstance3D
var _upper: MeshInstance3D
var _lower: MeshInstance3D
var _eye: MeshInstance3D


func _init() -> void:
	_glass = _bank(Banks.glass, _material(GLASS))
	_eye = _bank(Banks.eye, _material(EYE))
	var solar := _material(SLIT)
	_upper = _bank(Banks.upper, solar)
	_lower = _bank(Banks.lower, solar)
	_lower.rotation.z = PI


func _material(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	# Composite before the pilot and notes, even while the bank passes the camera.
	material.render_priority = -1
	return material


func _bank(mesh: ArrayMesh, material: ShaderMaterial) -> MeshInstance3D:
	var bank := MeshInstance3D.new()
	bank.mesh = mesh
	bank.material_override = material
	bank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bank.hide()
	add_child(bank)
	return bank


func present(kind: String, delta_ms: float, seed_fraction: float) -> void:
	var active := delta_ms < 340.0
	_glass.visible = active and kind == "glass"
	_upper.visible = active and kind == "slit"
	_lower.visible = _upper.visible
	_eye.visible = active and kind == "eye"
	var open := 1.0 - smoothstep(-1240.0, -300.0, delta_ms)
	var material: ShaderMaterial
	if _eye.visible:
		_eye.rotation.z = TAU * seed_fraction
		material = _eye.material_override
	elif _upper.visible:
		_upper.position.y = 1.72 * open
		_lower.position.y = -_upper.position.y
		material = _upper.material_override
	elif _glass.visible:
		material = _glass.material_override
	else:
		return
	material.set_shader_parameter(&"seconds", delta_ms * 0.001)
	material.set_shader_parameter(&"seed", seed_fraction)
