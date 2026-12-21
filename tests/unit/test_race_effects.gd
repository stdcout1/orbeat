extends TestCase

const MAIN := preload("res://scenes/main.tscn")
const SONG := "res://songs/dawnline"

var scene: Node3D
var player: Orb
var twin: Orb
var stage: OrbStage
var lens: ShaderMaterial


func before_each() -> void:
	scene = MAIN.instantiate()
	scene.set_script(null)
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(scene)
	player = scene.get_node("World/OrbA")
	twin = scene.get_node("World/OrbB")
	stage = scene.get_node("Post")
	stage.configure(scene.get_node("World"), scene.get_node("World/Camera3D"), [player, twin])
	lens = stage.material


func after_each() -> void:
	scene.free()


func test_gravity_stretches_smoke_in_world_axes_without_moving_the_core() -> void:
	player.position = Vector3(-1.5, 1, 0)
	var cloud := player.get_node("Geometry/Cloud") as MeshInstance3D
	var dust := player.get_node("Geometry/Dust") as GPUParticles3D
	for direction in [Vector2.RIGHT, Vector2.LEFT, Vector2(0, 1), Vector2.ZERO]:
		player.set_race(0.5, direction)
		player._process(0.1)
		assert_eq(player.visual_center(), Vector3(-1.5, 1, 0))
		assert_eq(cloud.material_override.get_shader_parameter("core_position"), player.position)
		assert_almost_eq(player.active_radius, 0.38)
		var offset := cloud.global_position - player.position
		assert_eq(dust.global_position, cloud.global_position)
		if direction == Vector2.ZERO:
			assert_eq(offset, Vector3.ZERO)
		else:
			var axis := Vector3(direction.x, direction.y, 0)
			assert_true(offset.dot(axis) > 0.38)
			assert_true(offset.normalized().is_equal_approx(axis))
			var extent := (cloud.global_basis.transposed() * axis).length()
			var width := (cloud.global_basis.transposed() * axis.cross(Vector3.BACK)).length()
			assert_true(extent > 2.0 * width)


func test_identity_reaches_all_parts_without_editing_the_shared_preset() -> void:
	var preset := player.params
	var changes := []
	var record := func() -> void: changes.append(true)
	preset.changed.connect(record)
	var cloud := player.get_node("Geometry/Cloud") as MeshInstance3D
	var flares := player.get_node("Geometry/Flares") as MeshInstance3D
	var dust := player.get_node("Geometry/Dust") as GPUParticles3D
	for hue in [0.0, 0.82]:
		player.set_race(hue, Vector2.ZERO)
		player._process(2.0)
		assert_almost_eq(cloud.material_override.get_shader_parameter("race_hue"), hue)
		assert_almost_eq(flares.material_override.get_shader_parameter("race_hue"), hue)
		assert_almost_eq(dust.draw_pass_1.material.get_shader_parameter("race_hue"), hue)
	preset.changed.disconnect(record)
	assert_true(changes.is_empty())


func test_hidden_twin_leaves_no_lens_history_or_snare_contour() -> void:
	var world := _dawnline()
	var ms := 43300.0
	stage.show_world(world, ms, world.route.sample(ms))
	stage._process(0.016)
	stage._process(0.016)
	assert_true(lens.get_shader_parameter("has_history"))
	assert_true(lens.get_shader_parameter("orbs")[1].z > 0.0)
	twin.hide()
	player.position = Vector3.ZERO
	player.set_race(0.75, Vector2.LEFT)
	stage.show_race(world, ms, 1.0, 450.0)
	stage._process(0.016)
	var slots: PackedVector4Array = lens.get_shader_parameter("orbs")
	assert_almost_eq(slots[0].x, 0.5)
	assert_almost_eq(slots[0].y, 0.5)
	assert_true(slots[0].z > 0.0)
	assert_true(lens.get_shader_parameter("sky_copies")[0].y > 0.6, "active snare")
	assert_eq(slots[1], Vector4.ZERO)
	assert_eq(lens.get_shader_parameter("effects")[1], Vector4.ZERO)
	assert_eq(lens.get_shader_parameter("echoes")[1], Vector4.ZERO)
	twin.position = Vector3(-3, 1, 0)
	stage._process(0.016)
	assert_eq(lens.get_shader_parameter("orbs"), slots)
	assert_false(lens.get_shader_parameter("has_history"))


func test_speed_warps_the_sky_and_distance_advances_stars_without_retiming_music() -> void:
	var world := _dawnline()
	var ms := 130235.0
	stage.show_race(world, ms, 0.0, 3500.0)
	var travel: float = lens.get_shader_parameter("sky_travel_s")
	var low: float = lens.get_shader_parameter("song_trip")
	var kick: float = lens.get_shader_parameter("sky_pinch")
	assert_true(kick > 0.7)
	stage.show_race(world, ms, 0.5, 3500.0)
	var middle: float = lens.get_shader_parameter("song_trip")
	assert_eq(lens.get_shader_parameter("sky_travel_s"), travel)
	stage.show_race(world, ms, 1.0, 3525.0)
	var high: float = lens.get_shader_parameter("song_trip")
	assert_true(middle > low and high - middle > middle - low)
	assert_true(low < 0.64 and high > 0.91, "pixel glass at top speed only")
	assert_almost_eq(lens.get_shader_parameter("sky_travel_s"), travel + 1.0)
	assert_almost_eq(lens.get_shader_parameter("sky_time"), 130.235)
	assert_almost_eq(lens.get_shader_parameter("tone"), world.fingerprint.tone)
	assert_eq(lens.get_shader_parameter("sky_pinch"), kick)


func test_race_suppresses_the_preview_flyby() -> void:
	var world := _dawnline()
	stage.show_world(world, 16125, world.route.sample(16125))
	assert_eq(lens.get_shader_parameter("flyby_visibility"), 1.0)
	stage.show_race(world, 16125, 0.5, 900.0)
	assert_eq(lens.get_shader_parameter("flyby_visibility"), 0.0)


func _dawnline() -> SongWorld:
	var package := M2mPackage.load(SONG + "/package") as M2mPackage
	return SongWorld.build(package, SONG, [])
