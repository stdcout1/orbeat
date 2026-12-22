extends TestCase

const SEATS := [{"id": 9, "name": "Us", "hue": 280}, {"id": 3, "name": "Flyer", "hue": 120}]
const DURATION := 20000

var scene := Node.new()
var world := SubViewport.new()
var camera := Camera3D.new()
var hud := RaceHud.new()
var pack := RacePack.new()
var flight := RaceFlight.new()
var station := Transform3D(Basis(Vector3.UP, 0.8), Vector3(7, -2, 10))


func before_each() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(scene)
	scene.add_child(world)
	world.add_child(camera)
	camera.transform = station.translated_local(Vector3.BACK * 11.0)
	scene.add_child(hud)
	var course := SongLibrary.Course.new()
	course.package = M2mPackage.new()
	course.package.duration_ms = DURATION
	hud.configure(course, flight, [])
	scene.add_child(pack)


func after_each() -> void:
	scene.free()


func _row(id: int, ms: int, mm: int, x := 1600, y := 400, dnf := false) -> Dictionary:
	return {"id": id, "song_ms": ms, "mm": mm, "x": x, "y": y, "dnf": dnf}


func _frame(ms: float) -> Vector2:
	flight.distance_m = ms * 0.025
	hud.present(ms)
	return pack.present(ms, station, flight)


func test_pass_crosses_player_plane_and_ties_by_distance_not_time() -> void:
	pack.configure(camera, hud, 9, SEATS, DURATION)
	var display := hud.get_child(-1) as RacePack.PackHud
	var formation := world.get_child(-1) as Node3D
	var rival := formation.get_child(0) as MeshInstance3D
	assert_eq(formation.get_child_count(), 1)
	assert_false(rival.visible)
	pack.receive([_row(9, 875, 21875), _row(3, 875, 18750)])
	pack.receive([_row(9, 1000, 25000), _row(3, 1000, 23750)])
	_frame(1000)
	assert_false(rival.is_visible_in_tree())
	assert_true(display.pennants._rear.has(rival))
	assert_true(display.pennants._flags.is_empty())
	assert_true(rival.global_position.is_equal_approx(station * Vector3(1.6, 0.4, 1.25)))
	assert_eq(display.place, 1)
	assert_eq(display.nearest.pilot, "Flyer")
	assert_almost_eq(display.mine.h, 280.0 / 360.0)
	assert_almost_eq(display.nearest.tint.h, 120.0 / 360.0)
	var tug := _frame(1000.0 + 125.0 / 1.5)
	assert_almost_eq(rival.position.z, 0.0)
	assert_true(rival.is_visible_in_tree())
	assert_true(display.pennants._rear.is_empty())
	assert_true(tug.x > 0.2 and tug.y > 0.0 and tug.length() <= 0.45)
	assert_eq(flight.xy, Vector2.ZERO)
	assert_eq(flight.pull, Vector2.ZERO)
	assert_false(display.tied)
	pack.receive([_row(9, 1083, 27075), _row(3, 1083, 27075)])
	_frame(1084)
	assert_true(display.tied)
	pack.receive([_row(9, 1125, 28125), _row(3, 1125, 28750)])
	_frame(1125)
	assert_true(rival.position.z < -0.6)
	assert_almost_eq(flight.distance_m, 28.125)
	assert_eq(display.place, 2)
	assert_false(display.tied)
	assert_almost_eq(display.horizon_m, 28.75 * DURATION / 1125.0)


func test_late_correction_updates_place_but_does_not_teleport_the_mesh() -> void:
	pack.configure(camera, hud, 9, SEATS, DURATION)
	var display := hud.get_child(-1) as RacePack.PackHud
	var rival := world.get_child(-1).get_child(0) as MeshInstance3D
	pack.receive([_row(9, 1000, 25000), _row(3, 1000, 24000)])
	_frame(1125)
	var before := rival.position
	assert_eq(display.place, 1)
	pack.receive([_row(9, 1125, 28125), _row(3, 1125, 28125, 1100)])
	_frame(1125)
	assert_eq(rival.position, before)
	assert_true(display.tied)
	_frame(1140)
	assert_true(rival.position.z < before.z and rival.position.z > 0.0)
	assert_true(rival.position.x < before.x and rival.position.x > 1.1)
	_frame(1380)
	assert_true(rival.position.z < 0.0)
	assert_true(display.tied)


func test_live_place_compares_the_same_tick_even_with_asymmetric_delays() -> void:
	for id: int in [3, 9]:
		pack.configure(camera, hud, id, SEATS, DURATION)
		var display := hud.get_child(-1) as RacePack.PackHud
		pack.receive([_row(9, 750, 18750), _row(3, 875, 21875)])
		pack.receive([_row(9, 1000, 25000), _row(3, 875, 21875)])
		_frame(1060.0 if id == 9 else 1100.0)
		assert_eq(display.place, 1)
		assert_true(display.tied)
		pack.receive([_row(9, 1000, 25000), _row(3, 1125, 29375)])
		_frame(1150)
		assert_eq(display.place, 2 if id == 9 else 1)
		assert_false(display.tied)
		pack.stop()


func test_missing_reports_coast_then_fade_and_resume_without_a_false_pass() -> void:
	pack.configure(camera, hud, 9, SEATS, DURATION)
	var rival := world.get_child(-1).get_child(0) as MeshInstance3D
	pack.receive([_row(9, 1000, 25000), _row(3, 1000, 25000)])
	pack.receive([_row(9, 1125, 28125), _row(3, 1125, 28750)])
	_frame(1125)
	pack.receive([_row(9, 1125, 28125), _row(3, 1125, 28750)])
	_frame(1375)
	assert_almost_eq(rival.position.z, -1.875)
	assert_eq(_frame(2000), Vector2.ZERO)
	assert_false(rival.visible)
	pack.receive([_row(9, 2000, 50000), _row(3, 2000, 51000, -2000, -1000)])
	var tug := _frame(2010)
	assert_true(rival.visible)
	assert_true(tug.x < 0.0 and tug.y < 0.0)
	assert_true(rival.position.z < -0.9)
	pack.receive([_row(9, 2000, 50000), _row(3, 2000, 51000, -2000, -1000, true)])
	assert_eq(_frame(2025), Vector2.ZERO)
	assert_false(rival.visible)
	var display := hud.get_child(-1) as RacePack.PackHud
	assert_eq(display.dropped, 1)
	assert_eq(display.nearest, null)
	assert_eq(display.place, 1)


func test_full_pack_bounds_clutter_and_field_without_losing_places() -> void:
	var seats := []
	var rows := []
	for i in 16:
		seats.append({"id": i, "name": "Pilot", "hue": i * 22})
		rows.append(_row(i, 5000, 125000 + (100 if i < 2 else 0)))
	pack.configure(camera, hud, 15, seats, DURATION)
	pack.receive(JSON.parse_string(JSON.stringify(rows)))
	var field := _frame(5000)
	assert_almost_eq(field.length(), 0.45)
	var count := 0
	for rival in world.get_child(-1).get_children():
		if rival.visible:
			count += 1
	assert_eq(count, RacePack.VISIBLE_LIMIT)
	var display := hud.get_child(-1) as RacePack.PackHud
	assert_eq(display.place, 3)
	assert_true(display.tied)
	assert_almost_eq(display.horizon_m, 500.4)


func test_stop_and_free_remove_both_viewport_and_hud_children() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var initial := hud.get_child_count()
	pack.configure(camera, hud, 9, SEATS, DURATION)
	pack.receive([_row(9, 1000, 25000), _row(3, 1000, 25000)])
	_frame(1000)
	pack.stop()
	pack.stop()
	assert_false(world.get_child(-1).visible)
	assert_false(hud.get_child(-1).visible)
	assert_eq(_frame(1250), Vector2.ZERO)
	await tree.process_frame
	assert_eq(world.get_child_count(), 1)
	assert_eq(hud.get_child_count(), initial)
	pack.configure(camera, hud, 9, SEATS, DURATION)
	pack.free()
	await tree.process_frame
	assert_eq(world.get_child_count(), 1)
	assert_eq(hud.get_child_count(), initial)
