extends TestCase

const SONG := "res://songs/dawnline"

var package: M2mPackage
var world: SongWorld
var course: RaceCourse


func before_each() -> void:
	package = M2mPackage.load(SONG + "/package")
	world = SongWorld.build(package, SONG, [])
	course = RaceCourse.new()
	course.configure(package, world, null, false)


func after_each() -> void:
	course.free()


func test_dawnline_passes_leave_reachable_exits_and_replay_after_seeks() -> void:
	var timing: SongTiming = package.timing
	var encounters: Dictionary[int, int] = {}
	var previous_ms := 0
	var centre_hits := 0
	var exit := Vector2.ZERO
	var readings: Dictionary[int, Dictionary] = {}
	for beat in timing.beats:
		var ms := beat.time_ms
		var nearest_exit := Vector2.INF
		var contact := -1
		for x in range(-4, 5):
			for y in range(-2, 3):
				var xy := Vector2(x, y)
				var reading := course.sample(ms, xy)
				assert_true(reading.pull.length() <= 1.00001)
				if reading.contact_id == -1:
					if xy.distance_to(exit) < nearest_exit.distance_to(exit):
						nearest_exit = xy
				else:
					contact = reading.contact_id
		if contact < 0:
			continue
		assert_false(encounters.has(contact), "encounter lasted multiple beats or reused an ID")
		assert_true(ms - previous_ms >= 2800, "passes too close at %d ms" % ms)
		assert_true(exit.distance_to(nearest_exit) < 3.0, "no nearby escape at %d ms" % ms)
		exit = nearest_exit
		if course.sample(ms, Vector2.ZERO).contact_id >= 0:
			centre_hits += 1
		encounters[contact] = ms
		readings[ms] = course.sample(ms, Vector2.ONE)
		previous_ms = ms
	assert_true(centre_hits > 5 and centre_hits < encounters.size(), "vary the dodge")
	var times := readings.keys()
	times.reverse()
	for ms in times:
		assert_eq(course.sample(ms, Vector2.ONE), readings[ms])
	course.configure(package, world, null, false)
	for ms in readings:
		assert_eq(course.sample(ms, Vector2.ONE), readings[ms])


func test_alternating_front_covers_both_corners_and_leaves_the_middle_open() -> void:
	var fronts := 0
	var expected := 0.0
	for well in course._wells:
		if well.front == 0.0:
			continue
		if fronts:
			assert_eq(well.front, expected)
		for y in [-2, 2]:
			var corner := Vector2(4.5 * well.front, y)
			assert_eq(course.sample(well.time_ms, corner).contact_id, well.time_ms)
			assert_eq(course.sample(well.time_ms - 100, corner).contact_id, -1)
			assert_eq(course.sample(well.time_ms, Vector2(0, y)).contact_id, -1)
		expected = -well.front
		fronts += 1
	assert_true(fronts >= 2)


func test_warning_pull_and_solid_contact_are_distinct() -> void:
	# A quiet opening well has radius 0.87 at the origin.
	world.fingerprint = SongFingerprint.new()
	course.configure(package, world, null, false)
	var first := _first_centre_pass()
	assert_true(first >= 2800)
	var warning := course.sample(first - 1500, Vector2(1, -1))
	assert_eq(warning.contact_id, -1)
	assert_true(warning.pull.x < 0.0 and warning.pull.y > 0.0)
	var edge := Vector2(0.87 + 0.38, 0.0)
	var rim := course.sample(first, edge)
	assert_true(rim.contact_id >= 0)
	assert_true(rim.pull.x < warning.pull.x and rim.pull.y == 0.0)
	assert_eq(course.sample(first, -edge).contact_id, rim.contact_id)
	assert_eq(course.sample(first, edge + Vector2(0.001, 0)).contact_id, -1)
	for offset in [-50, 50]:
		assert_eq(course.sample(first + offset, Vector2.ZERO).contact_id, first)
		assert_eq(course.sample(first + offset, edge).contact_id, -1)
	for offset in [-55, 55, -90, 90]:
		assert_eq(course.sample(first + offset, Vector2.ZERO).contact_id, -1)


func test_present_does_not_advance_or_consume_contacts() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var camera := Camera3D.new()
	camera.position.z = 11.0
	tree.root.add_child(camera)
	tree.root.add_child(course)
	course.configure(package, world, camera, false)
	assert_eq(course.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	assert_eq(course.size, tree.root.get_visible_rect().size)
	var ms := _first_centre_pass()
	var before := course.sample(ms, Vector2.RIGHT)
	assert_true(before.contact_id >= 0)
	course.present(ms, Vector2.RIGHT)
	course.present(ms + 8000.0, Vector2.LEFT)
	course.present(-500.0, Vector2.ZERO)
	assert_eq(course.sample(ms, Vector2.RIGHT), before)
	camera.free()


func test_a_steering_camera_passes_a_stationary_planet_on_the_beat() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var camera := Camera3D.new()
	tree.root.add_child(camera)
	tree.root.add_child(course)
	world.fingerprint = SongFingerprint.new()
	course.configure(package, world, camera, false)
	var ms := _first_centre_pass()
	course.present(ms - 2101, Vector2.ZERO)
	assert_eq(course.planet_radius, 0.0)
	var center := course.path.station(ms).origin
	for lead in [1800, 1200, 500, 0, -240, -560]:
		camera.transform = course.path.station(ms - lead).translated_local(Vector3(1.8, 0.2, 11))
		course.present(ms - lead, Vector2.RIGHT)
		assert_eq(course.planet_center, center)
		assert_almost_eq(course.planet_radius, 0.87)
		assert_eq(camera.is_position_behind(center), lead == -560)
		var projected := camera.unproject_position(center)
		camera.translate_object_local(Vector3.LEFT)
		course.present(ms - lead, Vector2.LEFT)
		assert_eq(course.planet_center, center)
		assert_true(camera.unproject_position(center).distance_to(projected) > 1.0)
	course.present(ms + RaceCourse.EXIT_MS + 1, Vector2.ZERO)
	assert_eq(course.planet_radius, 0.0)
	camera.free()


func test_hidden_or_detached_course_leaves_no_planet_in_the_race_viewport() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var viewport := SubViewport.new()
	var camera := Camera3D.new()
	camera.position.z = 11.0
	viewport.add_child(camera)
	tree.root.add_child(viewport)
	tree.root.add_child(course)
	var ms := _first_centre_pass()
	course.present(ms, Vector2.ZERO)
	assert_eq(course.planet_radius, 0.0)
	course.configure(package, world, camera, false)
	assert_true(viewport.find_children("*", "GeometryInstance3D", true, false).is_empty())
	course.present(ms, Vector2.ZERO)
	var geometry := viewport.find_children("*", "GeometryInstance3D", true, false)
	assert_false(geometry.is_empty())
	course.hide()
	assert_eq(course.planet_radius, 0.0)
	for item: GeometryInstance3D in geometry:
		assert_false(item.is_visible_in_tree())
	course.present(ms, Vector2.ZERO)
	assert_eq(course.planet_radius, 0.0)
	course.show()
	course.present(ms, Vector2.ZERO)
	assert_true(course.planet_radius > 0.0)
	tree.root.remove_child(course)
	assert_eq(course.planet_radius, 0.0)
	await tree.process_frame
	assert_true(viewport.find_children("*", "GeometryInstance3D", true, false).is_empty())
	viewport.free()


func test_removing_instrument_maps_clears_the_course() -> void:
	for entry in package.maps.duplicate():
		if entry.part != "full":
			package.maps.erase(entry)
	world = SongWorld.build(package, "", [])
	course.configure(package, world, null)
	for ms in range(-2000, package.duration_ms, 100):
		assert_eq(course.sample(ms, Vector2.ONE), {"pull": Vector2.ZERO, "contact_id": -1})


func test_full_only_import_builds_a_playable_course_from_the_selected_chart() -> void:
	var selected := package.load_map("full.normal") as ChartMap
	for entry in package.maps.duplicate():
		if entry.id != selected.id:
			package.maps.erase(entry)
	world = SongWorld.build(package, "", [], selected)
	course.configure(package, world, null)
	assert_true(_first_centre_pass() >= RaceCourse.MIN_GAP_MS)
	world.sky.apply_to(ShaderMaterial.new(), selected.notes[0].time_ms + 35)
	assert_true(world.sky.kick > 0.0)


func _first_centre_pass() -> int:
	var timing: SongTiming = package.timing
	for beat in timing.beats:
		var contact: int = course.sample(beat.time_ms, Vector2.ZERO).contact_id
		if contact >= 0:
			return contact
	return -1
