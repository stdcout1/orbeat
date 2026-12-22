class_name StarCurrent
extends Node3D

const SPAN_MS := 1000
const SLICES := 11
const STEPS := 20
const STREAM_DRIFT := 0.36

var _path: FlightPath
var _veil := ShaderMaterial.new()
var _wake := ShaderMaterial.new()
var _chunk := -999


func build(path: FlightPath, tone: float) -> void:
	_path = path
	_veil.shader = preload("res://scripts/race/course/current.gdshader")
	_wake.shader = preload("res://scripts/race/course/wake.gdshader")
	for material in [_veil, _wake]:
		material.set_shader_parameter(&"tone", tone)
		material.render_priority = -2
	for i in SLICES:
		var slice := MeshInstance3D.new()
		slice.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(slice)


func present(ms: float, rush: float) -> void:
	var drift := ms / SPAN_MS * STREAM_DRIFT
	_veil.set_shader_parameter(&"drift", drift)
	_wake.set_shader_parameter(&"drift", drift)
	_veil.set_shader_parameter(&"rush", rush)
	var chunk := floori(ms / SPAN_MS)
	if _chunk == chunk:
		return
	for i in range(chunk - 1, chunk + SLICES - 1):
		if i < _chunk - 1 or i >= _chunk + SLICES - 1:
			var slice := get_child(posmod(i, SLICES)) as MeshInstance3D
			var mesh := ArrayMesh.new()
			_ribbon(mesh, i, _veil, _mist)
			_ribbon(mesh, i, _wake, _crest)
			slice.mesh = mesh
	_chunk = chunk


func _mist(t: float, side: float, edge: float) -> Vector3:
	var phase := t * 1.44 + side * 2.4
	var x := side * (12.0 + 2.5 * sin(phase) - 2.1 * edge)
	var y := 5.6 * sin(phase * 0.68) + 7.4 * edge
	return Vector3(x, y, 0)


func _crest(t: float, side: float, edge: float) -> Vector3:
	var angle := 0.88 * sin(0.91 * t + side * 1.86) + 0.29 * cos(1.63 * t + side * 2.3)
	var x := side * (6.7 * cos(angle) - 2.8 * edge * sin(angle))
	var y := 4.8 * sin(angle) + 2.3 * edge * cos(angle)
	return Vector3(x, y, 0)


func _ribbon(mesh: ArrayMesh, chunk: int, material: ShaderMaterial, shape: Callable) -> void:
	var vertices := PackedVector3Array()
	var coords := PackedVector2Array()
	var triangles := PackedInt32Array()
	for j in STEPS + 1:
		var t := float(chunk) + j / float(STEPS)
		var frame := _path.station(t * SPAN_MS)
		for side: float in [-1.0, 1.0]:
			for edge: float in [-1.0, 1.0]:
				var v: Vector3 = shape.call(t, side, edge)
				vertices.append(frame * v)
				coords.append(Vector2(t + side * 4.0, edge))
			if j > 0:
				var i := vertices.size() - 6
				triangles.append_array(PackedInt32Array([i, i + 1, i + 4, i + 4, i + 1, i + 5]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = coords
	arrays[Mesh.ARRAY_INDEX] = triangles
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)
