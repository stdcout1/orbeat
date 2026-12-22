extends TestCase

var scene := Node.new()
var world := SubViewport.new()
var camera := Camera3D.new()
var hud := RaceHud.new()
var pack := RacePack.new()
var flight := RaceFlight.new()


func before_each() -> void:
	(Engine.get_main_loop() as SceneTree).root.add_child(scene)
	world.size = Vector2i(640, 360)
	scene.add_child(world)
	world.add_child(camera)
	camera.position.z = 11.0
	camera.fov = 34.0
	scene.add_child(hud)
	var course := SongLibrary.Course.new()
	course.package = M2mPackage.new()
	course.package.duration_ms = 20000
	hud.configure(course, flight, [])
	scene.add_child(pack)
	flight.distance_m = 125.0


func after_each() -> void:
	scene.free()


func _row(id: int, gap_mm: int, x: int, dnf := false) -> Dictionary:
	return {"id": id, "song_ms": 5000, "mm": 125000 + gap_mm, "x": x, "y": 0, "dnf": dnf}


func _start(rows: Array) -> RacePack.PackHud:
	var seats := []
	for row: Dictionary in rows:
		seats.append({"id": row.id, "name": "Pilot%d" % row.id, "hue": row.id * 20})
	pack.configure(camera, hud, 1, seats, 20000)
	pack.receive(rows)
	pack.present(5000, Transform3D.IDENTITY, flight)
	return hud.get_child(-1)


func test_name_follows_visible_pilot_not_offscreen_or_core_and_clears_on_drop() -> void:
	var rows := [_row(1, 0, 0), _row(2, 0, 0), _row(3, -4000, 4500), _row(4, 5000, -2600)]
	var display := _start(rows)
	var flags := display.pennants
	assert_eq(display.nearest.pilot, "Pilot2")
	assert_eq(flags.named.pilot, "Pilot4")
	assert_eq(flags._flags.size(), 1)
	var at := camera.unproject_position(flags.named.global_position) * 2.0
	assert_almost_eq(flags._flags[flags.named].end.x, at.x)
	world.size *= 2
	pack.present(5000, Transform3D.IDENTITY, flight)
	assert_almost_eq(flags._flags[flags.named].end.x, at.x)
	rows[3].dnf = true
	pack.receive(rows)
	pack.present(5000, Transform3D.IDENTITY, flight)
	assert_eq(display.dropped, 1)
	assert_eq(flags.named, null)
	assert_true(flags._flags.is_empty())


func test_tied_pack_has_distinct_marks_but_only_one_flag_per_cluster() -> void:
	var rows := [_row(1, 0, 0)]
	for id in range(2, 17):
		rows.append(_row(id, 0, 2100))
	var display := _start(rows)
	assert_eq(display._pilots.size(), 15)
	assert_true(display.tied)
	var flags := display.pennants
	assert_eq(flags._flags.size(), 1)
	assert_true(flags._flags.has(flags.named))
	var marks := PackedVector2Array([display.START])
	for pilot in display._pilots:
		var spot := display._stack_mark(display.START, marks)
		assert_false(display._occupied(spot, marks))
		assert_true(absf(spot.y - display.START.y) <= 16)
		marks.append(spot)
	pack.present(5651, Transform3D.IDENTITY, flight)
	assert_eq(flags.named, null)
	assert_true(flags._flags.is_empty())


func test_one_name_stays_stable_through_a_close_pass_then_hands_off() -> void:
	var rows := [_row(1, 0, 0), _row(2, 0, -2100), _row(3, 500, 2100)]
	var display := _start(rows)
	var flags := display.pennants
	assert_eq(flags._flags.size(), 2)
	assert_eq(flags.named.pilot, "Pilot2")
	for step in [1, 2]:
		for row: Dictionary in rows:
			row.song_ms += 125
			row.mm += 5125 if row.id == 2 else 3125
		flight.distance_m += 3.125
		pack.receive(rows)
		pack.present(5000 + step * 125, Transform3D.IDENTITY, flight)
		assert_eq(display.nearest.pilot, "Pilot3")
		assert_eq(flags.named.pilot, "Pilot2" if step == 1 else "Pilot3")


func test_rear_keeps_nearest_per_side_relative_to_player_and_preserves_front_and_rail() -> void:
	flight.xy.x = 2.0
	var rows := [_row(1, 0, 2000), _row(2, 4000, -900), _row(3, -15000, 2000)]
	for id in range(4, 10):
		rows.append(_row(id, -id * 300, 1000 if id % 2 == 0 else 3500))
	var display := _start(rows)
	var flags := display.pennants
	var front := pack._rivals[2]
	var center := pack._rivals[3]
	var left := pack._rivals[4]
	var right := pack._rivals[5]
	assert_eq(display.place, 2)
	assert_eq(display._pilots.size(), 8)
	assert_eq(display.nearest, left)
	assert_eq(flags.named, front)
	assert_true(front.visible)
	assert_eq(flags._flags.size(), 1)
	assert_eq(flags._rear.size(), 3)
	assert_true(flags._rear[left].x < 0.0)
	assert_true(flags._rear[right].x > 0.0)
	assert_eq(flags._rear[center], Vector2.DOWN)
	for rival in display._pilots:
		if rival != front:
			assert_false(rival.visible)
	for direction in flags._rear.values():
		var at := flags._chevron_at(direction)
		assert_true(at.y > flags._core.get_center().y)
		assert_true(flags.SAFE.has_point(at))
		assert_false(flags._flags[front].grow(16).has_point(at))
	rows[3].dnf = true
	pack.receive(rows)
	pack.present(5000, Transform3D.IDENTITY, flight)
	assert_false(flags._rear.has(left))
	assert_true(flags._rear.has(pack._rivals[6]))
	assert_eq(display.dropped, 1)
	assert_eq(display.place, 2)
	assert_eq(display._pilots.size(), 7)
	pack.present(5651, Transform3D.IDENTITY, flight)
	assert_true(flags._rear.is_empty())
	assert_true(display._pilots.is_empty())


func test_name_hands_back_to_one_chevron_as_player_passes() -> void:
	var rows := [_row(1, 0, 0), _row(2, 1000, -2400)]
	var display := _start(rows)
	var flags := display.pennants
	var rival := pack._rivals[2]
	assert_eq(flags.named, rival)
	assert_true(flags._rear.is_empty())
	flight.distance_m = 126.0
	pack.present(5000, Transform3D.IDENTITY, flight)
	assert_true(rival.visible)
	assert_eq(flags.named, rival)
	assert_true(flags._rear.is_empty())
	flight.distance_m += 0.1
	var tug := pack.present(5000, Transform3D.IDENTITY, flight)
	assert_true(tug.x < 0.0)
	assert_false(rival.visible)
	assert_eq(flags.named, null)
	assert_true(flags._flags.is_empty())
	assert_eq(flags._rear.size(), 1)
	assert_true(flags._rear[rival].x < 0.0)
	assert_eq(display.place, 2)
