extends TestCase

const ORB := preload("res://scenes/orb/orb.tscn")
const MODELS: Array[PackedScene] = [
	preload("res://models/orb_a.glb"),
	preload("res://models/orb_b.glb"),
]
const PRESETS: Array[OrbParams] = [
	preload("res://scenes/orb/orb_a.tres"),
	preload("res://scenes/orb/orb_b.tres"),
]


func test_models_carry_a_core_and_a_puff_layout() -> void:
	for model in MODELS:
		var instance := model.instantiate()
		assert_true(instance.find_child("core", true, false) != null, "%s: core" % model)
		var puffs := instance.find_children("puff_*", "MeshInstance3D", true, false)
		assert_true(puffs.size() >= 8 and puffs.size() < Orb.MAX_PUFFS, "%s: puffs" % model)
		instance.free()


func test_twins_have_different_layouts() -> void:
	var first := _puff_centers(MODELS[0])
	var second := _puff_centers(MODELS[1])
	assert_true(first != second, "the twins should not share a cloud layout")


func test_each_orb_builds_a_cloud_flares_and_dust() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for i in MODELS.size():
		var orb := ORB.instantiate() as Orb
		orb.params = PRESETS[i]
		orb.model = MODELS[i]
		tree.root.add_child(orb)
		for frame in 3:
			orb._process(1.0 / 30.0)
		var geometry := orb.get_node("Geometry")
		assert_true(geometry.get_node_or_null("Cloud") != null, "cloud volume")
		assert_true(geometry.get_node_or_null("Flares") != null, "flares")
		assert_true(geometry.get_node_or_null("Dust") != null, "dust")
		assert_eq(orb.puff_count(), _puff_centers(MODELS[i]).size() + 1, "puffs plus core smoke")
		orb.free()


func test_params_reach_the_shaders() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var params := PRESETS[0].duplicate() as OrbParams
	var orb := ORB.instantiate() as Orb
	orb.params = params
	orb.model = MODELS[0]
	tree.root.add_child(orb)
	params.glow = 2.2
	var cloud := (orb.get_node("Geometry/Cloud") as MeshInstance3D).material_override
	assert_almost_eq(cloud.get_shader_parameter(&"glow"), 2.2)
	var flares := (orb.get_node("Geometry/Flares") as MeshInstance3D).material_override
	assert_almost_eq(flares.get_shader_parameter(&"glow"), 2.2)
	params.flares = 1.0
	assert_almost_eq(flares.get_shader_parameter(&"strength"), 0.64)
	orb.free()


func test_twins_share_one_size() -> void:
	assert_almost_eq(PRESETS[0].radius, PRESETS[1].radius)


func _puff_centers(model: PackedScene) -> Array[Vector3]:
	var centers: Array[Vector3] = []
	var instance := model.instantiate()
	for node in instance.find_children("puff_*", "MeshInstance3D", true, false):
		centers.append((node as MeshInstance3D).position)
	instance.free()
	return centers
