extends TestCase

const MAIN := preload("res://scenes/main.tscn")

var scene: Node3D
var orb: Orb
var ribbons: OrbFlares
var cloud: ShaderMaterial


func before_each() -> void:
	scene = MAIN.instantiate()
	scene.set_script(null)
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	orb = scene.get_node("World/OrbA")
	ribbons = orb.get_node("Geometry/Flares")
	cloud = orb.get_node("Geometry/Cloud").material_override


func after_each() -> void:
	scene.free()


func test_close_up_releases_ray_and_ribbon_detail_even_with_the_same_pilot() -> void:
	var jitter: Variant = cloud.get_shader_parameter(&"jitter_axis")
	assert_true(jitter != Vector2.ZERO)
	var preview := _vertices().size()
	orb.set_race(0.6, Vector2.ZERO)
	orb._process(0.0)
	var flight := _vertices()
	assert_eq(flight.size(), preview)
	orb.scale = Vector3.ONE * 3.3
	orb.set_race(0.6, Vector2.ZERO)
	orb._process(0.0)
	assert_eq(cloud.get_shader_parameter(&"jitter_axis"), Vector2.ZERO)
	assert_true(_vertices().size() > flight.size())
	orb.scale = Vector3.ONE
	orb.set_race(0.6, Vector2.ZERO)
	orb._process(0.0)
	assert_eq(cloud.get_shader_parameter(&"jitter_axis"), jitter)
	assert_eq(_vertices(), flight)


func test_ribbon_strips_never_bridge_arcs_or_wrap_tip_to_root() -> void:
	for size in [1.0, 3.3]:
		orb.scale = Vector3.ONE * size
		orb.set_race(0.6, Vector2.ZERO)
		orb._process(0.75)
		var arrays := ribbons.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var arcs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var faces := 0
		for i in range(2, vertices.size()):
			var a := vertices[i - 2]
			var b := vertices[i - 1]
			var c := vertices[i]
			if a == b or b == c or c == a:
				continue
			faces += 1
			assert_eq(arcs[i], arcs[i - 1])
			assert_eq(arcs[i], arcs[i - 2])
			assert_almost_eq(absf(uv[i].x - uv[i - 2].x), 1.0 / OrbFlares.SEGMENTS)
		assert_true(faces >= orb.flare_count * OrbFlares.SEGMENTS * 2)


func _vertices() -> PackedVector3Array:
	return ribbons.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
