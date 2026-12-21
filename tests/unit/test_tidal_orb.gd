extends TestCase

const MAIN := preload("res://scenes/main.tscn")

var scene: Node3D
var orb: Orb


func before_each() -> void:
	scene = MAIN.instantiate()
	scene.set_script(null)
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(scene)
	orb = scene.get_node("World/OrbA")


func after_each() -> void:
	scene.free()


func test_stream_reaches_the_moving_planet_in_depth_and_releases() -> void:
	var center := Vector3(3, 1, -5)
	var radius := 1.2
	var pull := Vector2(center.x - orb.position.x, center.y - orb.position.y)
	orb.set_race(0.5, pull.normalized(), center, radius)
	orb._process(0.1)
	assert_true(_ribbon_distance(center) < radius)
	var next := Vector3(3, 1, 1)
	orb.set_race(0.5, pull.normalized(), next, radius)
	orb._process(0.1)
	assert_true(_ribbon_distance(next) < radius)
	assert_true(_ribbon_distance(center) > radius)
	orb.set_race(0.5, pull.normalized(), next, 0.0)
	orb._process(0.1)
	assert_true(_ribbon_distance(next) > radius)


func test_title_releases_the_planet_without_restarting_the_breath() -> void:
	var center := Vector3(4, 0, -5)
	var peak := 0.0
	var trough := 1.0
	for i in 12:
		orb.set_race(0.5, Vector2.RIGHT, center, 1.0)
		orb._process(1.0 / (12.0 * orb.params.breath_rate))
		peak = maxf(peak, orb.exhale)
		trough = minf(trough, orb.exhale)
	assert_true(peak > 0.5 and trough == 0.0)
	assert_true(_ribbon_distance(center) < 1.0)
	var exhale := orb.exhale
	orb.set_race(0.5, Vector2.ZERO)
	orb._process(0.0)
	assert_almost_eq(orb.exhale, exhale)
	assert_true(_ribbon_distance(center) > 1.0)
	orb.set_race(0.5, Vector2.RIGHT)
	orb._process(0.0)
	assert_true(_ribbon_distance(center) > 1.0, "no planet carried over from the old race")


func _ribbon_distance(point: Vector3) -> float:
	var ribbons := orb.get_node("Geometry/Flares") as MeshInstance3D
	var nearest := INF
	var vertices: PackedVector3Array = ribbons.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for vertex in vertices:
		nearest = minf(nearest, ribbons.to_global(vertex).distance_to(point))
	return nearest
