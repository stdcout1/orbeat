class_name Glassway
extends Node3D

const BORE := [
	Vector2(0, 8.6),
	Vector2(-6.95, 0.8),
	Vector2(-8.1, -2.5),
	Vector2(-6.6, -4.35),
	Vector2(6.6, -4.35),
	Vector2(8.1, -2.5),
	Vector2(6.95, 0.8)
]
const SLICE_MS := 62.5

var _passage: Updraft
var _shell: ShaderMaterial
var _lasers: Array[ShaderMaterial] = []


func build(path: FlightPath, passage: Updraft) -> void:
	_passage = passage
	var section := passage.section
	var gates := passage.gates
	_shell = _bank(_tube(path), preload("opal.gdshader"))
	_shell.render_priority = -3
	_shell.set_shader_parameter(
		&"span", (section.end_ms - section.start_ms) * FlightPath.DEPTH_PER_MS
	)
	_shell.set_shader_parameter(&"intensity", section.intensity)
	var stations := Vector3.ZERO
	for i in gates.size():
		var gate := gates[i]
		stations[i] = (gate.time_ms - section.start_ms) * FlightPath.DEPTH_PER_MS
		_lasers.append(_bank(_screen(path, gate), preload("laser.gdshader")))
	_shell.set_shader_parameter(&"stations", stations)
	hide()


func present(ms: float) -> void:
	visible = (
		ms >= _passage.section.start_ms - RaceCourse.PREVIEW_MS
		and ms <= _passage.section.end_ms + RaceCourse.EXIT_MS
	)
	if not visible:
		return
	var beat := _passage.timing.beat_at_ms(ms)
	_shell.set_shader_parameter(&"seconds", (ms - _passage.section.start_ms) * 0.001)
	_shell.set_shader_parameter(&"beat", beat)
	for i in _passage.gates.size():
		var delta := (ms - _passage.gates[i].time_ms) * 0.001
		_lasers[i].set_shader_parameter(&"seconds", delta)
		_lasers[i].set_shader_parameter(&"beat", beat)


func _bank(mesh: ArrayMesh, shader: Shader) -> ShaderMaterial:
	var pane := MeshInstance3D.new()
	var material := ShaderMaterial.new()
	material.shader = shader
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pane.mesh = mesh
	pane.material_override = material
	add_child(pane)
	return material


func _tube(path: FlightPath) -> ArrayMesh:
	var glass := SurfaceTool.new()
	glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	var duration := _passage.section.end_ms - _passage.section.start_ms
	var rows := ceili(duration / SLICE_MS)
	var edges := BORE.size()
	for j in rows + 1:
		var offset := duration * (float(j) / rows)
		var ms := _passage.section.start_ms + offset
		var frame := path.station(ms)
		for i in edges + 1:
			var corner: Vector2 = BORE[i % edges]
			glass.set_uv(Vector2(float(i) / edges, offset * FlightPath.DEPTH_PER_MS))
			glass.set_uv2(Vector2(_passage.timing.beat_at_ms(ms), i))
			glass.add_vertex(frame * Vector3(corner.x, corner.y, 0))
			if i > 0 and j > 0:
				var n := j * (edges + 1) + i
				var p := n - (edges + 1)
				for k in [p - 1, p, n, n, n - 1, p - 1]:
					glass.add_index(k)
	return glass.commit()


func _screen(path: FlightPath, gate: Updraft.LightGate) -> ArrayMesh:
	var screen := SurfaceTool.new()
	screen.begin(Mesh.PRIMITIVE_TRIANGLES)
	var front := path.station(gate.time_ms - RaceCourse.CROSSING_MS)
	var back := path.station(gate.time_ms + RaceCourse.CROSSING_MS)
	for side: float in [-1.0, 1.0]:
		var wall := PackedVector2Array()
		var cut := PackedVector2Array()
		var axis := gate.axis * side
		var lip := gate.center + axis * gate.half_width
		for i in BORE.size():
			var a: Vector2 = BORE[i - 1]
			var b: Vector2 = BORE[i]
			var da := (a - lip).dot(axis)
			var db := (b - lip).dot(axis)
			if (da < 0) != (db < 0):
				var crossing := a.lerp(b, da / (da - db))
				cut.append(crossing)
				wall.append(crossing)
			if db >= 0:
				wall.append(b)
		for i in range(1, wall.size() - 1):
			for k in [0, i, i + 1]:
				var point := wall[k]
				var delta := point - lip
				screen.set_uv(Vector2(delta.dot(axis), delta.cross(axis)))
				screen.set_uv2(Vector2.ZERO)
				screen.add_vertex(front * Vector3(point.x, point.y, 0))
		for i in [0, 1, 3, 0, 3, 2]:
			var point := cut[i % 2]
			var frame := front if i < 2 else back
			screen.set_uv(Vector2(0, (point - lip).cross(axis)))
			screen.set_uv2(Vector2(1, float(i >= 2)))
			screen.add_vertex(frame * Vector3(point.x, point.y, 0))
	return screen.commit()
