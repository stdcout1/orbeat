class_name RaceWarmup
extends SubViewport


static func prepare(parent: Node) -> void:
	if (
		OS.has_feature("web")
		and RenderingServer.get_current_rendering_method() == "gl_compatibility"
	):
		parent.add_child(RaceWarmup.new())


static func prime_moons(scenery: Viewport, station: Transform3D) -> void:
	var moon := CoursePlanet.new()
	scenery.add_child(moon)
	var hidden_at := -RaceCourse.PREVIEW_MS * 0.001
	moon.place(station, station, station.origin, Vector2.RIGHT, 1.0, 0, hidden_at, 0.5, true)
	RenderingServer.frame_post_draw.connect(moon.queue_free, CONNECT_ONE_SHOT)


func _init() -> void:
	own_world_3d = true
	gui_disable_input = true
	size = Vector2i(16, 16)
	render_target_update_mode = UPDATE_ONCE


func _ready() -> void:
	var camera := Camera3D.new()
	camera.environment = get_parent().get_viewport().find_world_3d().environment
	camera.position.z = 8.0
	camera.fov = 15.0
	add_child(camera)
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	quad.add_uv2 = true
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 12
	sphere.rings = 6

	for shader in [FlightGate.GLASS, FlightGate.SLIT, FlightGate.EYE, Orb.FLARE]:
		_mesh(quad, shader)
	_mesh(quad, preload("res://scripts/race/course/current.gdshader"))
	_mesh(quad, preload("res://scripts/race/course/wake.gdshader"))
	_mesh(quad, preload("res://scripts/race/course/heat.gdshader"))
	_mesh(quad, preload("res://scripts/race/updraft/laser.gdshader"))
	var opal := _mesh(quad, preload("res://scripts/race/updraft/opal.gdshader"))
	opal.set_shader_parameter(&"span", 1.0)
	_mesh(sphere, preload("res://scripts/race/course/well.gdshader"))
	var lunar := _mesh(sphere, preload("res://scripts/race/course/lunar.gdshader"))
	lunar.set_shader_parameter(&"side", 1.0)
	lunar.next_pass = _material(preload("res://scripts/race/course/powder.gdshader"))
	var rival := _mesh(quad, preload("res://scripts/race/pack/wake.gdshader"))
	rival.set_shader_parameter(&"light", 1.0)
	var strike := _mesh(quad, preload("res://scripts/race/strike.gdshader"))
	strike.set_shader_parameter(&"charge", 1.0)
	_mesh(sphere, Orb.cloud_shader)

	_batch(quad, Orb.DUST, true)
	_batch(sphere, preload("res://scripts/notes/pearl.gdshader"), true)
	_batch(quad, preload("res://scripts/notes/pearl_wake.gdshader"), true)
	_batch(quad, preload("res://scripts/notes/charge.gdshader"))
	_batch(sphere, preload("res://scripts/notes/shard.gdshader"))
	_batch(quad, preload("res://scripts/notes/trail.gdshader"))
	_batch(quad, preload("res://scripts/notes/impact.gdshader"))

	for shader in [
		OrbStage.lens_shader, OrbStage.AFTERIMAGE, preload("res://scripts/ui/phase_type.gdshader")
	]:
		var layer := ColorRect.new()
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.size = Vector2(size)
		layer.material = _material(shader)
		add_child(layer)
	RenderingServer.frame_post_draw.connect(queue_free, CONNECT_ONE_SHOT)


func _material(shader: Shader) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = shader
	if shader == Orb.cloud_shader or shader == OrbStage.lens_shader:
		material.set_shader_parameter(&"noise_grid", ValueNoise.grid())
	return material


func _mesh(mesh: Mesh, shader: Shader) -> ShaderMaterial:
	var sample := MeshInstance3D.new()
	sample.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sample.mesh = mesh
	sample.material_override = _material(shader)
	add_child(sample)
	return sample.material_override


func _batch(mesh: Mesh, shader: Shader, colors := false) -> void:
	var batch := ShardField.Batch.new(mesh, _material(shader), 1, colors)
	batch.draw(Transform3D.IDENTITY, Color(1.0, 0.5, 1.0, 0.25))
	batch.present()
	add_child(batch)
