extends TestCase

const MAIN := preload("res://scenes/main.tscn")
const SONG := "res://songs/dawnline"

var scene: Node3D
var camera: Camera3D
var player: Orb
var stage: OrbStage
var lens: ShaderMaterial
var world: SongWorld


func before_each() -> void:
	scene = MAIN.instantiate()
	scene.set_script(null)
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	camera = scene.get_node("World/Camera3D")
	player = scene.get_node("World/OrbA")
	player.position = Vector3.ZERO
	player.set_race(0.5, Vector2.ZERO)
	stage = scene.get_node("Post")
	stage.configure(scene.get_node("World"), camera, [player])
	lens = stage.material
	world = SongWorld.build(M2mPackage.load(SONG + "/package"), SONG, [])


func after_each() -> void:
	scene.free()


func test_bend_stars_peaks_at_the_player_not_the_camera() -> void:
	stage.show_race(world, 3187, 0.3, 80)
	var center := Vector3(1.5, 0, 0)
	stage.bend_stars(center, 1.0)
	var graze: float = lens.get_shader_parameter("flyby_proximity")
	assert_true(graze > 0.95)
	var size: float = lens.get_shader_parameter("flyby_radius_heights")
	camera.position.z *= 2.0
	stage.bend_stars(center, 1.0)
	assert_almost_eq(lens.get_shader_parameter("flyby_proximity"), graze)
	assert_almost_eq(lens.get_shader_parameter("flyby_radius_heights"), size * 0.5)
	player.position.x = -4.5
	stage.bend_stars(center, 1.0)
	var wide: float = lens.get_shader_parameter("flyby_proximity")
	assert_true(wide > 0.0 and wide < graze * 0.5)
	stage.bend_stars(center + Vector3.FORWARD * 25.0, 1.0)
	assert_true(lens.get_shader_parameter("flyby_proximity") < wide * 0.1)


func test_bend_stars_tapers_behind_a_turn_and_repeats_after_a_seek() -> void:
	stage.heading = Vector3.RIGHT
	camera.position = Vector3(-11, 0, 0)
	camera.look_at(Vector3.ZERO)
	var center := Vector3(3, 1.5, 0)
	stage.show_race(world, 7631, 0.5, 190)
	stage.bend_stars(center, 1.0)
	var approach: float = lens.get_shader_parameter("flyby_proximity")
	var projected: Vector2 = lens.get_shader_parameter("flyby_center_uv")
	stage.bend_stars(Vector3(-3, 1.5, 0), 1.0)
	var departure: float = lens.get_shader_parameter("flyby_proximity")
	assert_true(departure > 0.0 and departure < approach)
	stage.bend_stars(Vector3(-12, 1.5, 0), 1.0)
	assert_eq(lens.get_shader_parameter("flyby_visibility"), 0.0)
	stage.show_race(world, 3187, 0.3, 80)
	stage.bend_stars(Vector3.UP, 0.9)
	stage.show_race(world, 7631, 0.5, 190)
	stage.bend_stars(center, 1.0)
	assert_eq(lens.get_shader_parameter("flyby_center_uv"), projected)
	assert_eq(lens.get_shader_parameter("flyby_proximity"), approach)
	stage.bend_stars(Vector3.ZERO, 0.0)
	assert_eq(lens.get_shader_parameter("flyby_visibility"), 0.0)
	assert_eq(lens.get_shader_parameter("flyby_proximity"), 0.0)


func test_show_race_projects_the_heading_independently_of_world_position() -> void:
	stage.heading = Vector3(0.15, 0.08, -1).normalized()
	camera.rotation.z = 0.23
	stage.show_race(world, 3187, 0.3, 80)
	var horizon: Vector2 = lens.get_shader_parameter("horizon")
	assert_true(horizon.x > 0.5 and horizon.y < 0.5)
	var shift := Vector3(172, 85, -4000)
	camera.position += shift
	player.position += shift
	stage.show_race(world, 3187, 0.3, 80)
	var moved: Vector2 = lens.get_shader_parameter("horizon")
	assert_true(horizon.distance_to(moved) < 0.00001)
	stage.bend_stars(shift + Vector3.UP * 1.5, 1.0)
	assert_true(lens.get_shader_parameter("flyby_proximity") > 0.95)
	stage.show_title()
	assert_eq(stage.heading, Vector3.FORWARD)
	assert_eq(lens.get_shader_parameter("flyby_visibility"), 0.0)
	assert_eq(lens.get_shader_parameter("flyby_proximity"), 0.0)


func test_rush_builds_before_half_speed_without_retiming_the_song_or_preview() -> void:
	var ms := 16125.0
	var trip := world.trip_at(ms)
	stage.show_race(world, ms, 0.0, 880)
	var low: float = lens.get_shader_parameter("song_trip")
	var travel: float = lens.get_shader_parameter("sky_travel_s")
	stage.show_race(world, ms, 1.0, 880)
	var high: float = lens.get_shader_parameter("song_trip")
	assert_true(high > 0.76 + 0.24 * trip and high <= 1.0)
	stage.show_race(world, ms, 0.3, 880)
	var cruise: float = lens.get_shader_parameter("song_trip")
	assert_true(inverse_lerp(low, high, cruise) > 0.2)
	assert_eq(lens.get_shader_parameter("sky_travel_s"), travel)
	assert_almost_eq(lens.get_shader_parameter("sky_time"), ms * 0.001)
	stage.bend_stars(Vector3.UP, 1.0)
	stage.show_world(world, ms, world.route.sample(ms))
	assert_eq(lens.get_shader_parameter("song_trip"), trip)
	assert_eq(lens.get_shader_parameter("flyby_visibility"), 1.0)
	assert_eq(lens.get_shader_parameter("flyby_proximity"), 0.0)
